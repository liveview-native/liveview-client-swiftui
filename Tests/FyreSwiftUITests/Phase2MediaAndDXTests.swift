import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Synchronization
import Testing
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Synthetic PNG & Mock Fetcher Helpers

private enum Phase2TestFixtures {
    static func makePNGData(width: Int, height: Int, r: UInt8 = 64, g: UInt8 = 128, b: UInt8 = 255) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            throw FyreImageLoadError.decodeFailed
        }
        context.setFillColor(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = context.makeImage() else {
            throw FyreImageLoadError.decodeFailed
        }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw FyreImageLoadError.decodeFailed
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw FyreImageLoadError.decodeFailed
        }
        return mutableData as Data
    }

    @MainActor
    static func spinMainRunLoop(_ seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
    }

    @MainActor
    static func waitUntil(
        maxAttempts: Int = 200,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        if condition() { return true }
        for attempt in 0..<maxAttempts {
            await Task.yield()
            if condition() { return true }
            if attempt >= 10 {
                try? await Task.sleep(for: .milliseconds(10))
                if condition() { return true }
            }
        }
        return condition()
    }
}

private final class StubImageFetcher: FyreImageResourceFetcher, Sendable {
    private struct State: Sendable {
        var responses: [URL: Result<FyreImageFetchResponse, any Error>] = [:]
        var fetchCounts: [URL: Int] = [:]
        var totalFetchCount: Int = 0
        var cancelledCount: Int = 0
        var artificialDelay: Duration = .zero
    }

    private let state = Mutex(State())

    init(
        responses: [URL: Result<FyreImageFetchResponse, any Error>] = [:],
        artificialDelay: Duration = .zero
    ) {
        state.withLock {
            $0.responses = responses
            $0.artificialDelay = artificialDelay
        }
    }

    var totalFetchCount: Int {
        state.withLock { $0.totalFetchCount }
    }

    var cancelledCount: Int {
        state.withLock { $0.cancelledCount }
    }

    func fetchCount(for url: URL) -> Int {
        state.withLock { $0.fetchCounts[url] ?? 0 }
    }

    func setResponse(_ result: Result<FyreImageFetchResponse, any Error>, for url: URL) {
        state.withLock { $0.responses[url] = result }
    }

    func fetchImageData(from url: URL, maxBytes: Int) async throws -> FyreImageFetchResponse {
        let (delay, result): (Duration, Result<FyreImageFetchResponse, any Error>?) = state.withLock { state in
            state.totalFetchCount += 1
            state.fetchCounts[url, default: 0] += 1
            return (state.artificialDelay, state.responses[url])
        }

        if delay > .zero {
            do {
                try await Task.sleep(for: delay)
            } catch {
                state.withLock { $0.cancelledCount += 1 }
                throw error
            }
        }

        if Task.isCancelled {
            state.withLock { $0.cancelledCount += 1 }
            throw CancellationError()
        }

        guard let result else {
            throw FyreImageLoadError.invalidHTTPStatus(404)
        }
        let response = try result.get()
        if response.data.count > maxBytes {
            throw FyreImageLoadError.responseTooLarge(limitBytes: maxBytes)
        }
        return response
    }
}

// MARK: - FyreImageLoader Tests (#1585)

@Suite("Phase 2 Media: FyreImageLoader & AsyncImage")
struct Phase2ImageLoaderTests {
    @Test("ImageIO decoding decodes valid PNGs, downsamples oversized dimensions, and rejects corrupt bytes")
    func imageIODecodeAndDownsample() throws {
        let smallPNG = try Phase2TestFixtures.makePNGData(width: 12, height: 8)
        let small = try FyreImageLoader.decodeImage(from: smallPNG, maxPixelDimension: 128)
        #expect(small.pixelWidth == 12)
        #expect(small.pixelHeight == 8)
        #expect(small.byteCost >= 12 * 8 * 4)

        let largePNG = try Phase2TestFixtures.makePNGData(width: 128, height: 64)
        let downsampled = try FyreImageLoader.decodeImage(from: largePNG, maxPixelDimension: 32)
        #expect(max(downsampled.pixelWidth, downsampled.pixelHeight) == 32)
        #expect(downsampled.pixelWidth == 32)
        #expect(downsampled.pixelHeight == 16)

        #expect(throws: FyreImageLoadError.emptyResponse) {
            _ = try FyreImageLoader.decodeImage(from: Data())
        }
        #expect(throws: FyreImageLoadError.decodeFailed) {
            _ = try FyreImageLoader.decodeImage(from: Data("not-a-valid-image".utf8))
        }
    }

    @Test("FyreDefaultImageFetcher rejects non-HTTP(S) schemes before touching the network")
    func defaultFetcherRejectsUnsafeSchemes() async {
        let fetcher = FyreDefaultImageFetcher()
        let fileURL = URL(fileURLWithPath: "/etc/hosts")
        await #expect(throws: FyreImageLoadError.unsupportedScheme("file")) {
            _ = try await fetcher.fetchImageData(from: fileURL, maxBytes: 1024)
        }

        let jsURL = URL(string: "javascript:alert(1)")!
        await #expect(throws: FyreImageLoadError.unsupportedScheme("javascript")) {
            _ = try await fetcher.fetchImageData(from: jsURL, maxBytes: 1024)
        }
    }

    @Test("FyreImageLoader coalesces concurrent requests and hits cache synchronously afterwards")
    func requestCoalescingAndSyncCacheHit() async throws {
        let url = URL(string: "https://cdn.fyre.local/avatar.png")!
        let png = try Phase2TestFixtures.makePNGData(width: 16, height: 16)
        let fetcher = StubImageFetcher(
            responses: [url: .success(FyreImageFetchResponse(data: png, mimeType: "image/png", statusCode: 200))],
            artificialDelay: .milliseconds(40)
        )
        let loader = FyreImageLoader(fetcher: fetcher)

        #expect(loader.cachedImage(for: url) == nil)

        let results = try await withThrowingTaskGroup(of: FyreDecodedImage.self) { group in
            for _ in 0..<6 {
                group.addTask {
                    try await loader.loadImage(from: url)
                }
            }
            var images: [FyreDecodedImage] = []
            for try await img in group {
                images.append(img)
            }
            return images
        }

        #expect(results.count == 6)
        #expect(fetcher.fetchCount(for: url) == 1)
        #expect(loader.inFlightRequestCount == 0)
        #expect(loader.cachedEntryCount == 1)
        #expect(loader.cachedImage(for: url)?.pixelWidth == 16)

        // Subsequent load uses cache without fetching again.
        let cachedReload = try await loader.loadImage(from: url)
        #expect(cachedReload.pixelWidth == 16)
        #expect(fetcher.fetchCount(for: url) == 1)
    }

    @Test("Cancelling one coalesced waiter preserves shared fetch; cancelling last waiter cancels fetch")
    func coalescedCancellationSemantics() async throws {
        let sharedURL = URL(string: "https://cdn.fyre.local/shared.png")!
        let soloURL = URL(string: "https://cdn.fyre.local/solo.png")!
        let png = try Phase2TestFixtures.makePNGData(width: 10, height: 10)
        let fetcher = StubImageFetcher(
            responses: [
                sharedURL: .success(FyreImageFetchResponse(data: png, mimeType: "image/png", statusCode: 200)),
                soloURL: .success(FyreImageFetchResponse(data: png, mimeType: "image/png", statusCode: 200)),
            ],
            artificialDelay: .milliseconds(120)
        )
        let loader = FyreImageLoader(fetcher: fetcher)

        let cancelledWaiter = Task { try await loader.loadImage(from: sharedURL) }
        let survivingWaiter = Task { try await loader.loadImage(from: sharedURL) }

        try? await Task.sleep(for: .milliseconds(25))
        cancelledWaiter.cancel()

        do {
            _ = try await cancelledWaiter.value
            Issue.record("Cancelled waiter should have thrown CancellationError")
        } catch is CancellationError {
            // Expected
        }

        let survivingImage = try await survivingWaiter.value
        #expect(survivingImage.pixelWidth == 10)
        #expect(fetcher.fetchCount(for: sharedURL) == 1)
        #expect(fetcher.cancelledCount == 0)

        // Solo waiter cancellation must cancel the underlying fetch.
        let soloTask = Task { try await loader.loadImage(from: soloURL) }
        try? await Task.sleep(for: .milliseconds(25))
        soloTask.cancel()
        do {
            _ = try await soloTask.value
            Issue.record("Solo cancelled task should have thrown CancellationError")
        } catch is CancellationError {
            // Expected
        }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(fetcher.cancelledCount == 1)
        #expect(loader.inFlightRequestCount == 0)
    }

    @Test("LRU eviction enforces maxEntries and maxMemoryBytes and clears on engine memory pressure")
    @MainActor
    func lruEvictionAndEngineMemoryPressure() async throws {
        let urlA = URL(string: "https://cdn.fyre.local/a.png")!
        let urlB = URL(string: "https://cdn.fyre.local/b.png")!
        let urlC = URL(string: "https://cdn.fyre.local/c.png")!
        let png = try Phase2TestFixtures.makePNGData(width: 8, height: 8)
        let fetcher = StubImageFetcher(responses: [
            urlA: .success(FyreImageFetchResponse(data: png)),
            urlB: .success(FyreImageFetchResponse(data: png)),
            urlC: .success(FyreImageFetchResponse(data: png)),
        ])

        let config = FyreImageLoaderConfiguration(
            maxEntries: 2,
            maxMemoryBytes: 1024 * 1024,
            maxDownloadBytes: 1024 * 1024,
            maxPixelDimension: 1024
        )
        let loader = FyreImageLoader(fetcher: fetcher, configuration: config)

        _ = try await loader.loadImage(from: urlA)
        _ = try await loader.loadImage(from: urlB)
        // Touch A so B becomes least-recently-used.
        #expect(loader.cachedImage(for: urlA) != nil)
        _ = try await loader.loadImage(from: urlC)

        #expect(loader.cachedEntryCount == 2)
        #expect(loader.cachedImage(for: urlA) != nil)
        #expect(loader.cachedImage(for: urlC) != nil)
        #expect(loader.cachedImage(for: urlB) == nil)

        // Byte-budget enforcement: 2 images of 16x16 (~1024 bytes each) with 1500 byte budget keeps only newest.
        let bigPNG = try Phase2TestFixtures.makePNGData(width: 16, height: 16)
        let decodedSample = try FyreImageLoader.decodeImage(from: bigPNG)
        let byteFetcher = StubImageFetcher(responses: [
            urlA: .success(FyreImageFetchResponse(data: bigPNG)),
            urlB: .success(FyreImageFetchResponse(data: bigPNG)),
        ])
        let byteLoader = FyreImageLoader(
            fetcher: byteFetcher,
            configuration: FyreImageLoaderConfiguration(
                maxEntries: 10,
                maxMemoryBytes: decodedSample.byteCost + 16,
                maxDownloadBytes: 1024 * 1024,
                maxPixelDimension: 1024
            )
        )
        _ = try await byteLoader.loadImage(from: urlA)
        _ = try await byteLoader.loadImage(from: urlB)
        #expect(byteLoader.cachedEntryCount == 1)
        #expect(byteLoader.cachedByteCount <= decodedSample.byteCost + 16)
        #expect(byteLoader.cachedImage(for: urlB) != nil)

        // Engine adopts host.imageResourceFetcher and clears cache on memory pressure.
        let host = ProgrammaticMockHost()
        host.imageResourceFetcher = fetcher
        let engine = FyreEngine(host: host)
        _ = try await engine.imageLoader.loadImage(from: urlA)
        #expect(engine.imageLoader.cachedEntryCount == 1)

        engine.handleMemoryPressure(.critical)
        #expect(engine.imageLoader.cachedEntryCount == 0)
        #expect(engine.imageLoader.cachedByteCount == 0)

        await engine.shutdown()
    }

    @Test("FyreImageLoader enforces maxDownloadBytes ceiling on fetched payloads")
    func enforcesMaxDownloadBytes() async throws {
        let url = URL(string: "https://cdn.fyre.local/oversized.png")!
        let png = try Phase2TestFixtures.makePNGData(width: 32, height: 32)
        let fetcher = StubImageFetcher(responses: [
            url: .success(FyreImageFetchResponse(data: png))
        ])
        let loader = FyreImageLoader(
            fetcher: fetcher,
            configuration: FyreImageLoaderConfiguration(
                maxEntries: 8,
                maxMemoryBytes: 1024 * 1024,
                maxDownloadBytes: max(1, png.count - 1),
                maxPixelDimension: 1024
            )
        )
        await #expect(throws: FyreImageLoadError.responseTooLarge(limitBytes: max(1, png.count - 1))) {
            _ = try await loader.loadImage(from: url)
        }
        #expect(loader.cachedEntryCount == 0)
    }

    #if os(macOS)
    @Test("Mounted <AsyncImage> loads through engine.imageLoader and handles failure without spurious diagnostics")
    @MainActor
    func asyncImageUsesEngineImageLoader() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let successURL = URL(string: "https://cdn.fyre.local/banner.png")!
            let failureURL = URL(string: "https://cdn.fyre.local/broken.png")!
            let png = try Phase2TestFixtures.makePNGData(width: 24, height: 24)
            let fetcher = StubImageFetcher(responses: [
                successURL: .success(FyreImageFetchResponse(data: png, mimeType: "image/png", statusCode: 200)),
                failureURL: .failure(FyreImageLoadError.invalidHTTPStatus(503)),
            ])

            let host = ProgrammaticMockHost()
            host.imageResourceFetcher = fetcher
            let engine = FyreEngine(host: host)
            let session = try await engine.openTab(url: URL(string: "https://cdn.fyre.local/")!)

            let doc = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [
                    FyreSubtreeNode(
                        id: 2,
                        kind: .element,
                        tagName: "VStack",
                        children: [
                            FyreSubtreeNode(
                                id: 3,
                                kind: .element,
                                tagName: "AsyncImage",
                                attributes: ["url": successURL.absoluteString, "scale": "2"],
                                children: [
                                    FyreSubtreeNode(
                                        id: 4,
                                        kind: .element,
                                        tagName: "AsyncImage",
                                        attributes: ["template": "phase.success", "image": "true", "style": "resizable().frame(width: 24, height: 24)"]
                                    ),
                                ]
                            ),
                            FyreSubtreeNode(
                                id: 5,
                                kind: .element,
                                tagName: "AsyncImage",
                                attributes: ["url": failureURL.absoluteString],
                                children: [
                                    FyreSubtreeNode(
                                        id: 6,
                                        kind: .element,
                                        tagName: "Text",
                                        attributes: ["template": "phase.failure"],
                                        children: [FyreSubtreeNode(id: 7, kind: .text, textValue: "Fallback")]
                                    ),
                                ]
                            ),
                        ]
                    ),
                ]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let hosting = NSHostingView(rootView: FyreView(session: session).frame(width: 320, height: 240))
            hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 240)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 320, height: 240),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }

            let loaded = await Phase2TestFixtures.waitUntil {
                Phase2TestFixtures.spinMainRunLoop(0.01)
                return fetcher.fetchCount(for: successURL) == 1
                    && fetcher.fetchCount(for: failureURL) == 1
                    && engine.imageLoader.cachedImage(for: successURL) != nil
            }
            #expect(loaded == true)
            #expect(session.debugDiagnostics.isEmpty)

            await engine.shutdown()
        }
    }
    #endif
}

// MARK: - FyreFontRegistry Tests (#1585)

@Suite("Phase 2 Media: FyreFontRegistry", .serialized)
struct Phase2FontRegistryTests {
    @Test("Rejects non-file URLs, missing files, empty data, oversized data, and corrupt bytes with FYRE-FONT-001")
    @MainActor
    func rejectsInvalidFontInputsWithDiagnostics() async {
        await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var observed: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { observed.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let registry = FyreFontRegistry()
            let remoteURL = URL(string: "https://fyre.local/font.ttf")!
            #expect(throws: FyreFontRegistrationError.invalidFileURL(remoteURL)) {
                _ = try registry.registerFont(at: remoteURL)
            }

            let missingURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("fyre-nonexistent-\(UUID().uuidString).ttf")
            #expect(throws: FyreFontRegistrationError.invalidFileURL(missingURL.standardizedFileURL)) {
                _ = try registry.registerFont(at: missingURL)
            }

            #expect(throws: FyreFontRegistrationError.emptyData) {
                _ = try registry.registerFont(data: Data())
            }

            let oversized = Data(repeating: 0, count: FyreFontRegistry.maxFontBytes + 1)
            #expect(throws: FyreFontRegistrationError.dataTooLarge(limitBytes: FyreFontRegistry.maxFontBytes)) {
                _ = try registry.registerFont(data: oversized)
            }

            #expect(throws: FyreFontRegistrationError.invalidFontData) {
                _ = try registry.registerFont(data: Data("not-a-font-file".utf8))
            }

            let receivedDiagnostics = await Phase2TestFixtures.waitUntil {
                observed.filter { $0.code == "FYRE-FONT-001" }.count >= 5
            }
            #expect(receivedDiagnostics == true)
            #expect(registry.registeredFontCount == 0)
        }
    }

    @Test("Registers valid font bytes, deduplicates identical payloads, and cleans up on unregisterAll()")
    func registersAndDeduplicatesValidFontBytes() throws {
        let candidatePaths = [
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/Supplemental/Courier New.ttf",
            "/System/Library/Fonts/Supplemental/Georgia.ttf",
            "/System/Library/Fonts/Monaco.ttf",
            "/System/Library/Fonts/Geneva.ttf",
        ]
        guard let fontPath = candidatePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            return
        }

        let fontData = try Data(contentsOf: URL(fileURLWithPath: fontPath))
        let registry = FyreFontRegistry()
        defer { registry.unregisterAll() }

        let first = try registry.registerFont(data: fontData, fileExtension: "ttf")
        #expect(!first.familyNames.isEmpty)
        #expect(!first.postScriptNames.isEmpty)
        #expect(registry.registeredFontCount == 1)
        #expect(registry.isRegistered(familyName: first.familyNames[0]))
        #expect(FileManager.default.fileExists(atPath: first.fileURL.path))

        // Identical bytes deduplicate without writing another file or incrementing count.
        let second = try registry.registerFont(data: fontData, fileExtension: "ttf")
        #expect(second == first)
        #expect(registry.registeredFontCount == 1)

        registry.unregisterAll()
        #expect(registry.registeredFontCount == 0)
        #expect(registry.registeredFamilyNames.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: first.fileURL.path))
    }
}

// MARK: - Developer Experience Tests (#1586)

@Suite("Phase 2 DX: Unified Logging, DevTools Lifecycle & Highlight Overlay", .serialized)
struct Phase2DeveloperExperienceTests {
    @Test("FyreLoggers uses unified dev.fyre.crane subsystem and console .error emits FYRE-CONSOLE-001")
    @MainActor
    func unifiedLoggingAndConsoleErrorDiagnostics() async throws {
        #expect(FyreLoggers.subsystem == "dev.fyre.crane")

        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var observed: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { observed.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host)
            try await engine.start()

            host.emitConsole(level: .info, message: "Regular info log")
            host.emitConsole(level: .warning, message: "Regular warning log")
            host.emitConsole(level: .error, message: "Uncaught ReferenceError: phx is not defined")

            let received = await Phase2TestFixtures.waitUntil {
                observed.contains { $0.code == "FYRE-CONSOLE-001" }
            }
            #expect(received == true)
            let consoleErrors = observed.filter { $0.code == "FYRE-CONSOLE-001" }
            #expect(consoleErrors.count == 1)
            #expect(consoleErrors.first?.category == .console)
            #expect(consoleErrors.first?.severity == .error)
            #expect(consoleErrors.first?.message.contains("Uncaught ReferenceError") == true)

            #if DEBUG
            #expect(engine.consoleDiagnostics.count == 1)
            #expect(engine.consoleDiagnosticsRevision >= 1)
            engine.clearConsoleDiagnostics()
            #expect(engine.consoleDiagnostics.isEmpty)
            #endif

            await engine.shutdown()
        }
    }

    #if DEBUG
    @Test("DevTools starts automatically when configured and stops strictly BEFORE host.shutdown() (GH #202)")
    @MainActor
    func devToolsSafeTeardownOrder() async throws {
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host)
        let options = FyreDevToolsOptions(
            enabled: true,
            host: "127.0.0.1",
            port: 9333,
            enableMCP: true,
            mcpPort: 9334
        )
        engine.devToolsOptions = options

        try await engine.start()
        let info = try #require(engine.activeDevToolsInfo)
        #expect(info.port == 9333)
        #expect(info.inspectorURL?.absoluteString == "ws://127.0.0.1:9333/devtools/browser/mock")
        #expect(info.mcpURL?.absoluteString == "http://127.0.0.1:9334/mcp")
        #expect(host.recordedDevToolsStarts == [options])

        await engine.shutdown()
        #expect(engine.activeDevToolsInfo == nil)
        #expect(host.devToolsStopCount == 1)

        // Verify strict GH #202 ordering: hostStart -> devToolsStart -> devToolsStop -> hostShutdown.
        #expect(host.lifecycleTrace == [
            .hostStart,
            .devToolsStart(options),
            .devToolsStop,
            .hostShutdown,
        ])
    }

    @Test("DevTools startup failure during engine.start() degrades resiliently with FYRE-DEVTOOLS-001")
    @MainActor
    func devToolsStartupFailureDegradesGracefully() async throws {
        struct BindError: Error, LocalizedError {
            var errorDescription: String? { "Address already in use" }
        }

        try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            var observed: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { observed.append($0) }
            defer { FyreDiagnostics.removeObserver(token) }

            let host = ProgrammaticMockHost()
            host.setStubDevToolsStartError(BindError())
            let engine = FyreEngine(host: host)
            engine.devToolsOptions = FyreDevToolsOptions(enabled: true, host: "127.0.0.1", port: 9222)

            // Engine still boots even if DevTools port is already bound.
            try await engine.start()
            #expect(engine.isStarted == true)
            #expect(engine.activeDevToolsInfo == nil)
            #expect(observed.contains { $0.code == "FYRE-DEVTOOLS-001" })

            // Explicit startDevTools(_:) still throws for callers handling bind errors directly.
            await #expect(throws: BindError.self) {
                _ = try await engine.startDevTools(.standard)
            }

            await engine.shutdown()
            // Never calls stopDevTools when DevTools never became active.
            #expect(host.devToolsStopCount == 0)
        }
    }

    #if os(macOS)
    @Test("DEBUG Overlay.highlightNode & filterable FyreDiagnosticsOverlay mount and update cleanly")
    @MainActor
    func debugHighlightAndDiagnosticsOverlayLiveMount() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            let host = ProgrammaticMockHost()
            let engine = FyreEngine(host: host)
            engine.devToolsOptions = FyreDevToolsOptions(enabled: true, host: "127.0.0.1", port: 9444)
            let session = try await engine.openTab(url: URL(string: "https://fyre.local/inspect")!)

            let doc = FyreSubtreeNode(
                id: 1,
                kind: .document,
                children: [
                    FyreSubtreeNode(
                        id: 42,
                        kind: .element,
                        tagName: "Text",
                        attributes: ["id": "hero-title"],
                        children: [FyreSubtreeNode(id: 43, kind: .text, textValue: "Inspectable Node")]
                    ),
                ]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: doc)])
            #expect(await Phase2TestFixtures.waitUntil { session.store.node(for: 42) != nil } == true)

            session.geometry.updateNode(
                42,
                frame: FyreRect(x: 24, y: 40, width: 180, height: 32),
                isRendered: true,
                zOrder: 1,
                renderedText: "Inspectable Node"
            )
            session.setHighlightedNode(42, label: "<Text#42>")
            #expect(session.highlightedNodeID == 42)
            #expect(session.highlightLabel == "<Text#42>")
            #expect(session.geometryRevision >= 1)

            session.recordDiagnostic("Sample warning", category: "modifier", severity: .warning, code: "FYRE-MOD-001")
            host.emitConsole(level: .error, message: "Sample console failure")
            #expect(await Phase2TestFixtures.waitUntil { !engine.consoleDiagnostics.isEmpty } == true)

            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.finishLaunching()

            let hosting = NSHostingView(rootView: FyreView(session: session).frame(width: 400, height: 300))
            hosting.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
            let window = NSWindow(
                contentRect: NSRect(x: -2000, y: -2000, width: 400, height: 300),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.contentView = hosting
            window.makeKeyAndOrderFront(nil)
            window.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            Phase2TestFixtures.spinMainRunLoop(0.05)

            // Fresh document reset clears active highlight cleanly.
            let nextDoc = FyreSubtreeNode(
                id: 100,
                kind: .document,
                children: [FyreSubtreeNode(id: 101, kind: .element, tagName: "VStack")]
            )
            host.emitOps(tabID: session.id, ops: [.resetDocument(root: nextDoc)])
            #expect(await Phase2TestFixtures.waitUntil { session.highlightedNodeID == nil } == true)

            window.contentView = nil
            window.orderOut(nil)
            await engine.shutdown()
        }
    }
    #endif
    #endif
}

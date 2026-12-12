import Foundation
import SwiftUI
import Synchronization
import Testing
#if canImport(CoreText)
import CoreText
#endif
#if os(macOS)
import AppKit
#endif
@testable import FyreBridge
@testable import FyreSwiftUI

// MARK: - Deterministic Test Doubles

/// Deterministic test double for ``FyreReachabilityProviding`` so offline/online transitions
/// never depend on live OS network state.
private final class LifecycleMockReachabilityProvider: FyreReachabilityProviding, Sendable {
    private struct State: Sendable {
        var onUpdate: (@Sendable (FyreReachabilitySnapshot) -> Void)?
        var startCount: Int = 0
        var stopCount: Int = 0
        var isRunning: Bool = false
    }

    private let state = Mutex(State())

    var startCount: Int {
        state.withLock { $0.startCount }
    }

    var isRunning: Bool {
        state.withLock { $0.isRunning }
    }

    func start(onUpdate: @escaping @Sendable (FyreReachabilitySnapshot) -> Void) {
        state.withLock { state in
            state.startCount += 1
            state.isRunning = true
            state.onUpdate = onUpdate
        }
    }

    func stop() {
        state.withLock { state in
            state.stopCount += 1
            state.isRunning = false
            state.onUpdate = nil
        }
    }

    func emit(_ snapshot: FyreReachabilitySnapshot) {
        let callback = state.withLock { $0.onUpdate }
        callback?(snapshot)
    }
}

/// Deterministic mock font fetcher so `<head><FontFace src="https://..."/></head>` tests never
/// perform live network I/O while still verifying exact fetch dispatch and deduplication.
private final class LifecycleMockFontFetcher: FyreFontResourceFetcher, Sendable {
    private struct State: Sendable {
        var responses: [URL: Result<FyreFontFetchResponse, any Error>] = [:]
        var fetchCounts: [URL: Int] = [:]
    }

    private let state = Mutex(State())

    init(responses: [URL: Result<FyreFontFetchResponse, any Error>] = [:]) {
        state.withLock { $0.responses = responses }
    }

    func fetchCount(for url: URL) -> Int {
        state.withLock { $0.fetchCounts[url] ?? 0 }
    }

    func fetchFontData(from url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse {
        let responseResult: Result<FyreFontFetchResponse, any Error>? = state.withLock { state in
            state.fetchCounts[url, default: 0] += 1
            return state.responses[url]
        }
        guard let responseResult else {
            throw FyreFontRegistrationError.invalidHTTPStatus(404)
        }
        let response = try responseResult.get()
        if response.data.count > maxBytes {
            throw FyreFontRegistrationError.dataTooLarge(limitBytes: maxBytes)
        }
        return response
    }
}

// MARK: - Lifecycle Templates & PWA Offline UX Test Suite

@Suite("VML §3.1/§3.3 Lifecycle Templates, 4-Tier Cascade & PWA Offline UX", .serialized)
struct LifecycleTemplatesTests {
    // MARK: - Shared Helpers

    private static let bundledLifecycleVML = """
    <!doctype swiftui+vml>
    <vml>
      <head>
        <VStack template="launch">
          <Text>Bundled Launch</Text>
        </VStack>
        <VStack template="connecting">
          <Text>Bundled Connecting</Text>
        </VStack>
        <VStack template="disconnected">
          <Text>Bundled Offline</Text>
          <Button action="retry">Retry</Button>
        </VStack>
        <VStack template="error">
          <Text context="errorMessage">Bundled Error Fallback</Text>
          <Button action="retry">Retry</Button>
        </VStack>
      </head>
    </vml>
    """

    private static func makeBundledTemplateSet() throws -> FyreLifecycleTemplateSet {
        try FyreLifecycleTemplateSet(vml: bundledLifecycleVML, source: .bundled)
    }

    private static func makeIsolatedTempDirectory(label: String = "lifecycle") throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fyre-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func loadSystemFontSample() -> Data? {
        #if canImport(CoreText)
        let candidates = ["Helvetica", "HelveticaNeue", "Arial", "Menlo", "Courier"]
        for name in candidates {
            let ctFont = CTFontCreateWithName(name as CFString, 16, nil)
            if let fontURL = CTFontCopyAttribute(ctFont, kCTFontURLAttribute) as? URL,
               fontURL.isFileURL,
               let data = try? Data(contentsOf: fontURL),
               !data.isEmpty
            {
                return data
            }
        }
        #endif
        return nil
    }

    @MainActor
    private static func spinMainRunLoop(_ seconds: TimeInterval = 0.015) {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private static func waitUntil(
        maxAttempts: Int = 200,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        if condition() { return true }
        for attempt in 0..<maxAttempts {
            await Task.yield()
            if condition() { return true }
            if attempt >= 10 {
                spinMainRunLoop(0.01)
                try? await Task.sleep(for: .milliseconds(10))
                if condition() { return true }
            }
        }
        return condition()
    }

    private static func collectTextValues(in subtree: FyreSubtreeNode) -> [String] {
        var result: [String] = []
        var stack: [FyreSubtreeNode] = [subtree]
        while let node = stack.popLast() {
            if node.kind == .text, !node.textValue.isEmpty {
                result.append(node.textValue)
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return result
    }

    @MainActor
    private static func collectTextValues(in root: FyreNode?) -> [String] {
        guard let root else { return [] }
        var result: [String] = []
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            if node.kind == .text, !node.textValue.isEmpty {
                result.append(node.textValue)
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return result
    }

    private static func findSubtreeNode(
        in root: FyreSubtreeNode,
        where predicate: (FyreSubtreeNode) -> Bool
    ) -> FyreSubtreeNode? {
        var stack: [FyreSubtreeNode] = [root]
        while let node = stack.popLast() {
            if predicate(node) {
                return node
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    private static func collectAllNodeIDs(in root: FyreSubtreeNode) -> [FyreNodeID] {
        var ids: [FyreNodeID] = []
        var stack: [FyreSubtreeNode] = [root]
        while let node = stack.popLast() {
            ids.append(node.id)
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return ids
    }

    @MainActor
    private static func findLiveNode(
        in root: FyreNode?,
        where predicate: (FyreNode) -> Bool
    ) -> FyreNode? {
        guard let root else { return nil }
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            if predicate(node) {
                return node
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    @MainActor
    private static func collectLiveNodeIDs(in root: FyreNode) -> [FyreNodeID] {
        var ids: [FyreNodeID] = []
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            ids.append(node.id)
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return ids
    }

    #if os(macOS)
    @MainActor
    private static func mountOffscreenWindow<V: View>(
        rootView: V,
        size: CGSize = CGSize(width: 420, height: 300)
    ) -> (window: NSWindow, hosting: NSHostingView<V>) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: size.width, height: size.height),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return (window, hosting)
    }

    @MainActor
    private static func clickWindowPoint(in window: NSWindow, windowPoint: NSPoint) -> Bool {
        guard let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: windowPoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        ),
        let up = NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: windowPoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.01,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0.0
        ) else {
            return false
        }
        window.sendEvent(down)
        window.sendEvent(up)
        return true
    }

    @MainActor
    private static func clickContentPoint(in window: NSWindow, contentFrame: CGRect) -> Bool {
        guard contentFrame.width > 0, contentFrame.height > 0 else { return false }
        let contentHeight = window.contentView?.bounds.height ?? window.contentLayoutRect.height
        let clickPt = NSPoint(
            x: contentFrame.midX,
            y: contentHeight - contentFrame.midY
        )
        return clickWindowPoint(in: window, windowPoint: clickPt)
    }

    @MainActor
    private static func clickViewPoint(in window: NSWindow, globalFrame: CGRect) -> Bool {
        guard globalFrame.width > 0, globalFrame.height > 0 else { return false }
        let winH = window.contentView?.bounds.height ?? window.contentLayoutRect.height
        let titlebarH = window.frame.height - window.contentLayoutRect.height
        let clickPt = NSPoint(
            x: globalFrame.midX,
            y: winH - globalFrame.midY + titlebarH
        )
        return clickWindowPoint(in: window, windowPoint: clickPt)
    }
    #endif

    // MARK: - 1. Fresh App Store Install, Offline (Tier 3 Bundled Fallback)

    @Test("1. Fresh install offline resolves Tier 3 bundled templates, logs FYRE-NAV-003, and mounts cleanly")
    @MainActor
    func freshInstallOfflineUsesBundledFallbackAndLogsFYRENAV003() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            let tempDir = try Self.makeIsolatedTempDirectory(label: "tier3-bundled")
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let bundledSet = try Self.makeBundledTemplateSet()
            #expect(bundledSet[.launch]?.source == .bundled)
            #expect(bundledSet[.connecting]?.source == .bundled)
            #expect(bundledSet[.disconnected]?.source == .bundled)
            #expect(bundledSet[.error]?.source == .bundled)

            // Verify missing bundle resource throws typed error cleanly.
            do {
                _ = try FyreLifecycleTemplateSet.fromBundle(.main, resource: "__fyre_missing_lifecycle_template__")
                Issue.record("Expected FyreLifecycleTemplateError.resourceNotFound")
            } catch let error as FyreLifecycleTemplateError {
                #expect(
                    error == .resourceNotFound(
                        resource: "__fyre_missing_lifecycle_template__",
                        extension: "vml"
                    )
                )
            }

            let store = FyreLifecycleTemplateStore(
                bundledTemplates: bundledSet,
                cacheDirectory: tempDir
            )
            let host = LocalVMLMockHost()
            host.setSimulatedOffline(true)

            let engine = FyreEngine(host: host, lifecycleTemplateStore: store)
            let uncachedURL = try #require(URL(string: "https://fresh.example.com/welcome"))
            let origin = try #require(FyreLifecycleTemplateStore.originKey(for: uncachedURL))
            #expect(origin == "https://fresh.example.com")

            // Tier 3 bundled fallback resolves before any network or disk cache exists.
            let resolvedLaunch = try #require(engine.lifecycleTemplates.template(for: .launch, origin: origin))
            let resolvedDisconnected = try #require(engine.lifecycleTemplates.template(for: .disconnected, origin: origin))
            #expect(resolvedLaunch.source == .bundled)
            #expect(resolvedDisconnected.source == .bundled)
            #expect(resolvedLaunch.vml.contains("Bundled Launch"))
            #expect(resolvedDisconnected.vml.contains("Bundled Offline"))

            var observedDiagnostics: [FyreDiagnosticEvent] = []
            let diagToken = FyreDiagnostics.addObserver { observedDiagnostics.append($0) }
            defer { FyreDiagnostics.removeObserver(diagToken) }

            let session = try await engine.openTab(url: uncachedURL)

            let failedOffline = await Self.waitUntil {
                session.lastNavigationFailure?.isOffline == true
            }
            #expect(failedOffline == true)
            #expect(session.hasRenderedBody == false)
            #expect(session.activeOrigin == origin)
            #expect(session.lastFailedNavigationURL == uncachedURL)
            #expect(session.lastNavigationFailure?.isOffline == true)
            if case let .disconnected(reason) = session.connectionState {
                #expect(reason?.isEmpty == false)
            } else {
                Issue.record("Expected .disconnected(reason:), got \(session.connectionState)")
            }

            // FYRE-NAV-003 diagnostic must be recorded on both the session and FyreDiagnostics.
            #expect(session.debugDiagnostics.contains { $0.code == "FYRE-NAV-003" })
            #expect(observedDiagnostics.contains { $0.code == "FYRE-NAV-003" })

            // Render isolated FyreLifecycleTemplateView cleanly with zero new view/tag/modifier errors.
            let templateView = FyreLifecycleTemplateView(
                template: resolvedDisconnected,
                engine: engine,
                session: session,
                hasRenderedBody: false,
                context: FyreLifecycleRenderContext(
                    errorMessage: session.lastNavigationFailure?.message,
                    statusCode: session.lastNavigationFailure?.statusCode,
                    url: uncachedURL
                ),
                onAction: { _ in }
            )
            .frame(width: 360, height: 240)
            let templateRenderer = ImageRenderer(content: templateView)
            #expect(templateRenderer.cgImage != nil)

            // Render FyreView(session:) cleanly via ImageRenderer.
            let fyreRenderer = ImageRenderer(
                content: FyreView(session: session).frame(width: 360, height: 240)
            )
            #expect(fyreRenderer.cgImage != nil)

            // Mount FyreView(session:) in a real offscreen macOS window and confirm clean mount with zero view errors.
            #if os(macOS)
            do {
                let (window, hosting) = Self.mountOffscreenWindow(
                    rootView: FyreView(session: session).frame(width: 360, height: 240),
                    size: CGSize(width: 360, height: 240)
                )
                defer {
                    window.contentView = nil
                    window.orderOut(nil)
                }
                Self.spinMainRunLoop(0.03)
                hosting.layoutSubtreeIfNeeded()
                #expect(hosting.bounds.size == CGSize(width: 360, height: 240))
            }
            #endif

            let nonNavDiagnostics = session.debugDiagnostics.filter { $0.code != "FYRE-NAV-003" }
            #expect(nonNavDiagnostics.isEmpty)

            // Verify Tier 4 built-in fallback (empty bundled templates) also renders cleanly without crashing.
            let emptyStore = FyreLifecycleTemplateStore(
                bundledTemplates: FyreLifecycleTemplateSet(),
                cacheDirectory: nil
            )
            let tier4Host = LocalVMLMockHost()
            tier4Host.setSimulatedOffline(true)
            let tier4Engine = FyreEngine(host: tier4Host, lifecycleTemplateStore: emptyStore)
            #expect(tier4Engine.lifecycleTemplates.template(for: .disconnected, origin: origin) == nil)
            let tier4Session = try await tier4Engine.openTab(url: uncachedURL)
            let tier4FailedOffline = await Self.waitUntil { tier4Session.lastNavigationFailure?.isOffline == true }
            #expect(tier4FailedOffline == true)
            let tier4Renderer = ImageRenderer(
                content: FyreView(session: tier4Session).frame(width: 360, height: 240)
            )
            #expect(tier4Renderer.cgImage != nil)

            await tier4Engine.shutdown()
            await engine.shutdown()
            }
        }
    }

    // MARK: - 2. First Online Connect Overrides Bundled Templates & Extracts <FontFace> + <link rel="stylesheet">

    @Test("2. First online connect overrides bundled templates (Tier 1 live remote head), extracts FontFace/link stylesheet, and never renders head inline")
    @MainActor
    func firstOnlineConnectOverridesBundledHeadTemplatesExtractsFontFaceAndStyleURLs() async throws {
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            try await TestGlobalStateGate.withDiagnosticsIsolation(minimumSeverity: .warning) {
            let tempDir = try Self.makeIsolatedTempDirectory(label: "tier1-live-head")
            let fontCacheDir = tempDir.appendingPathComponent("fonts", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let fontURL = try #require(URL(string: "https://cdn.example.com/head.ttf"))
            let sampleFontData = Self.loadSystemFontSample() ?? Data("dummy".utf8)
            let fontFetcher = LifecycleMockFontFetcher(
                responses: [
                    fontURL: .success(
                        FyreFontFetchResponse(data: sampleFontData, mimeType: "font/ttf", statusCode: 200)
                    ),
                ]
            )
            let fontRegistry = FyreFontRegistry(
                fetcher: fontFetcher,
                cacheConfiguration: FyreFontCacheConfiguration(cacheDirectory: fontCacheDir)
            )

            let bundledSet = try Self.makeBundledTemplateSet()
            let store = FyreLifecycleTemplateStore(
                bundledTemplates: bundledSet,
                cacheDirectory: tempDir
            )
            let host = LocalVMLMockHost()
            host.fontResourceFetcher = fontFetcher

            let homeURL = try #require(URL(string: "https://app.example.com/home"))
            let origin = try #require(FyreLifecycleTemplateStore.originKey(for: homeURL))

            let remoteDocumentVML = """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <link rel="stylesheet" type="text/swiftui+vss" href="/styles/main.vss"/>
                <link rel="stylesheet" type="text/vss" href="/styles/tokens.vss"/>
                <link rel="stylesheet" type="text/compose+vss" href="/styles/android-only.vss"/>
                <link rel="alternate stylesheet" href="/styles/alt.vss"/>
                <link rel="manifest" href="/manifest.webmanifest"/>
                <FontFace family="HeadFont" src="https://cdn.example.com/head.ttf"/>
                <VStack template="launch"><Text>Remote Launch Splash</Text></VStack>
                <VStack template="disconnected" presentation="overlay"><Text>Remote Offline Overlay</Text></VStack>
                <VStack template="error" presentation="replace"><Text context="errorMessage">Remote Error Page</Text></VStack>
              </head>
              <body>
                <VStack>
                  <Text id="body-greeting">Hello Body</Text>
                </VStack>
              </body>
            </vml>
            """
            host.registerRoute("/home", vml: remoteDocumentVML)

            let engine = FyreEngine(
                host: host,
                fontRegistry: fontRegistry,
                lifecycleTemplateStore: store
            )
            let session = try await engine.openTab(url: homeURL)

            let loaded = await Self.waitUntil {
                session.hasRenderedBody && session.connectionState == .connected
            }
            #expect(loaded == true)
            #expect(session.hasRenderedBody == true)
            #expect(session.connectionState == .connected)
            #expect(session.headStyleURLs == ["/styles/main.vss", "/styles/tokens.vss"])
            #expect(session.activeOrigin == origin)

            // Verify structured <head> extraction for <link rel="stylesheet">, <FontFace>, and lifecycle templates.
            let root = try #require(session.store.root)
            let extracted = FyreLifecycleTemplateSet.extractHead(from: root, baseURL: homeURL)
            #expect(extracted.hasHeadElement == true)
            #expect(extracted.styleURLs == ["/styles/main.vss", "/styles/tokens.vss"])
            #expect(extracted.fontFaces.count == 1)
            #expect(extracted.fontFaces.first?.family == "HeadFont")
            #expect(extracted.fontFaces.first?.sourceURL == fontURL)

            // Wait for asynchronous <FontFace> load dispatch against mock fetcher (zero live network).
            let fetchedFont = await Self.waitUntil {
                fontFetcher.fetchCount(for: fontURL) == 1
            }
            #expect(fetchedFont == true)

            // Tier 1 live remote <head> overrides bundled templates with exact presentation attributes.
            let liveLaunch = try #require(engine.lifecycleTemplates.template(for: .launch, origin: origin))
            let liveDisconnected = try #require(engine.lifecycleTemplates.template(for: .disconnected, origin: origin))
            let liveError = try #require(engine.lifecycleTemplates.template(for: .error, origin: origin))
            let unchangedConnecting = try #require(engine.lifecycleTemplates.template(for: .connecting, origin: origin))

            #expect(liveLaunch.source == .liveRemoteHead)
            #expect(liveLaunch.presentation == .automatic)
            #expect(liveLaunch.vml.contains("Remote Launch Splash"))
            #expect(liveLaunch.subtree.attributes["template"] == nil)

            #expect(liveDisconnected.source == .liveRemoteHead)
            #expect(liveDisconnected.presentation == .overlay)
            #expect(liveDisconnected.vml.contains("Remote Offline Overlay"))

            #expect(liveError.source == .liveRemoteHead)
            #expect(liveError.presentation == .replace)
            #expect(liveError.vml.contains("Remote Error Page"))

            // Non-overridden kinds remain on Tier 3 bundled fallback.
            #expect(unchangedConnecting.source == .bundled)

            // Verify <head> is NOT rendered inline in NodeView: renders cleanly with zero diagnostics.
            let renderer = ImageRenderer(
                content: FyreView(session: session).frame(width: 400, height: 300)
            )
            #expect(renderer.cgImage != nil)
            #expect(session.debugDiagnostics.isEmpty)

            // On macOS, also mount in NSHostingView and verify zero <head> nodes are ever tracked
            // in session.geometry while <body>'s Text node IS rendered and tracked.
            #if os(macOS)
            do {
                let headNode = try #require(Self.findLiveNode(in: root) { $0.kind == .element && $0.tagName == "head" })
                let bodyTextNode = try #require(Self.findLiveNode(in: root) { $0.explicitID == "body-greeting" })
                let headDescendantIDs = Self.collectLiveNodeIDs(in: headNode)

                let (window, hosting) = Self.mountOffscreenWindow(
                    rootView: FyreView(session: session).frame(width: 400, height: 300),
                    size: CGSize(width: 400, height: 300)
                )
                defer {
                    window.contentView = nil
                    window.orderOut(nil)
                }

                let bodyTracked = await Self.waitUntil {
                    Self.spinMainRunLoop(0.01)
                    hosting.layoutSubtreeIfNeeded()
                    return session.geometry.layoutBox(for: bodyTextNode.id) != nil
                }
                #expect(bodyTracked == true)
                for headID in headDescendantIDs {
                    #expect(session.geometry.layoutBox(for: headID) == nil)
                }
                #expect(session.debugDiagnostics.isEmpty)
            }
            #endif

            await engine.lifecycleTemplates.flushPersistence()
            await engine.shutdown()
            }
        }
    }

    // MARK: - 3. Strict VML §3.3.1 <head>-Only Scoping

    @Test("3. Strict VML §3.3.1 head-only scoping ignores template attributes in body and nested head descendants")
    @MainActor
    func strictHeadOnlyScopingIgnoresBodyTemplateSlots() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "head-only-scoping")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bundledSet = try Self.makeBundledTemplateSet()
        let store = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: tempDir
        )
        let host = LocalVMLMockHost()

        let bodySlotVML = """
        <!doctype swiftui+vml>
        <vml>
          <head></head>
          <body>
            <VStack>
              <Text template="error">Body Slot Only</Text>
              <Text template="disconnected">Not Lifecycle</Text>
            </VStack>
          </body>
        </vml>
        """
        host.registerRoute("/slots", vml: bodySlotVML)

        // Direct VML initializer with <vml><head></head><body>...</body></vml> must extract zero lifecycle templates.
        let parsedBodySlotSet = try FyreLifecycleTemplateSet(vml: bodySlotVML, source: .liveRemoteHead)
        #expect(parsedBodySlotSet.isEmpty == true)

        // Document with <vml> and no <head> must also extract zero lifecycle templates.
        let noHeadVML = """
        <vml>
          <body>
            <VStack template="error"><Text>No Head Element</Text></VStack>
          </body>
        </vml>
        """
        let parsedNoHeadSet = try FyreLifecycleTemplateSet(vml: noHeadVML, source: .liveRemoteHead)
        #expect(parsedNoHeadSet.isEmpty == true)

        // Nested grandchildren inside <head> (not direct children of <head>) must be ignored per §3.3.1.
        let nestedHeadVML = """
        <vml>
          <head>
            <VStack>
              <Text template="error">Nested Not Direct Child</Text>
              <Text template="disconnected">Nested Disconnected</Text>
            </VStack>
          </head>
          <body><Text>Body Content</Text></body>
        </vml>
        """
        let parsedNestedHeadSet = try FyreLifecycleTemplateSet(vml: nestedHeadVML, source: .liveRemoteHead)
        #expect(parsedNestedHeadSet.isEmpty == true)

        // Live session serving bodySlotVML must extract empty templates and NEVER override bundled error/disconnected.
        let engine = FyreEngine(host: host, lifecycleTemplateStore: store)
        let slotsURL = try #require(URL(string: "https://slots.example.com/slots"))
        let origin = try #require(FyreLifecycleTemplateStore.originKey(for: slotsURL))

        let session = try await engine.openTab(url: slotsURL)
        let slotsLoaded = await Self.waitUntil { session.hasRenderedBody && session.connectionState == .connected }
        #expect(slotsLoaded == true)

        let root = try #require(session.store.root)
        let extraction = FyreLifecycleTemplateSet.extractHead(from: root, baseURL: slotsURL)
        #expect(extraction.hasHeadElement == true)
        #expect(extraction.templates.isEmpty == true)

        let errorTemplate = try #require(engine.lifecycleTemplates.template(for: .error, origin: origin))
        let disconnectedTemplate = try #require(engine.lifecycleTemplates.template(for: .disconnected, origin: origin))
        #expect(errorTemplate.source == .bundled)
        #expect(disconnectedTemplate.source == .bundled)
        #expect(errorTemplate.vml.contains("Bundled Error Fallback"))
        #expect(disconnectedTemplate.vml.contains("Bundled Offline"))

        // Also check live extractHead on nestedHeadVML and noHeadVML.
        host.registerRoute("/nested", vml: nestedHeadVML)
        host.registerRoute("/nohead", vml: noHeadVML)

        session.navigate(to: try #require(URL(string: "https://slots.example.com/nested")))
        let nestedLoaded = await Self.waitUntil {
            Self.collectTextValues(in: session.store.root).contains("Body Content")
        }
        #expect(nestedLoaded == true)
        let nestedRoot = try #require(session.store.root)
        #expect(FyreLifecycleTemplateSet.extractHead(from: nestedRoot).templates.isEmpty == true)
        #expect(engine.lifecycleTemplates.template(for: .error, origin: origin)?.source == .bundled)

        session.navigate(to: try #require(URL(string: "https://slots.example.com/nohead")))
        let noHeadLoaded = await Self.waitUntil {
            Self.collectTextValues(in: session.store.root).contains("No Head Element")
        }
        #expect(noHeadLoaded == true)
        let noHeadRoot = try #require(session.store.root)
        let noHeadExtraction = FyreLifecycleTemplateSet.extractHead(from: noHeadRoot)
        #expect(noHeadExtraction.hasHeadElement == false)
        #expect(noHeadExtraction.templates.isEmpty == true)
        #expect(engine.lifecycleTemplates.template(for: .error, origin: origin)?.source == .bundled)

        await engine.shutdown()
    }

    // MARK: - 4. Disk Persistence Across Relaunch (Tier 2 Cached Remote <head>)

    @Test("4. Disk persistence restores Tier 2 cached remote head across relaunch offline and clearCachedTemplates falls back to bundled")
    @MainActor
    func diskPersistenceRestoresCachedRemoteHeadAcrossRelaunchAndClearsCleanly() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "tier2-disk-cache")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bundledSet = try Self.makeBundledTemplateSet()
        let homeURL = try #require(URL(string: "https://relaunch.example.com/home"))
        let origin = try #require(FyreLifecycleTemplateStore.originKey(for: homeURL))

        // Launch 1 (Online): receive updated server <head> templates and flush atomic persistence.
        let host1 = LocalVMLMockHost()
        host1.registerRoute(
            "/home",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <VStack template="launch"><Text>Server Updated Launch v2</Text></VStack>
                <VStack template="disconnected" presentation="overlay"><Text>Server Updated Offline v2</Text></VStack>
                <VStack template="error" presentation="replace"><Text context="errorMessage">Server Updated Error v2</Text></VStack>
              </head>
              <body><VStack><Text>Online Home</Text></VStack></body>
            </vml>
            """
        )
        let store1 = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: tempDir
        )
        let engine1 = FyreEngine(host: host1, lifecycleTemplateStore: store1)
        let session1 = try await engine1.openTab(url: homeURL)
        let session1Loaded = await Self.waitUntil { session1.hasRenderedBody && session1.connectionState == .connected }
        #expect(session1Loaded == true)
        #expect(engine1.lifecycleTemplates.template(for: .disconnected, origin: origin)?.source == .liveRemoteHead)

        await engine1.lifecycleTemplates.flushPersistence()

        let expectedCacheFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: origin, in: tempDir)
        #expect(FileManager.default.fileExists(atPath: expectedCacheFile.path))

        await engine1.shutdown()

        // Launch 2 (Offline): brand-new FyreEngine on the SAME temp cacheDirectory with old bundled templates.
        let host2 = LocalVMLMockHost()
        host2.setSimulatedOffline(true)
        let store2 = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: tempDir
        )
        let engine2 = FyreEngine(host: host2, lifecycleTemplateStore: store2)

        // BEFORE any network response, Tier 2 disk cache must override old Tier 3 bundled templates.
        let cachedDisconnected = try #require(engine2.lifecycleTemplates.template(for: .disconnected, origin: origin))
        let cachedLaunch = try #require(engine2.lifecycleTemplates.template(for: .launch, origin: origin))
        let cachedError = try #require(engine2.lifecycleTemplates.template(for: .error, origin: origin))
        let fallbackConnecting = try #require(engine2.lifecycleTemplates.template(for: .connecting, origin: origin))

        #expect(cachedDisconnected.source == .cachedRemoteHead)
        #expect(cachedDisconnected.presentation == .overlay)
        #expect(cachedDisconnected.vml.contains("Server Updated Offline v2"))
        #expect(!cachedDisconnected.vml.contains("Bundled Offline"))

        #expect(cachedLaunch.source == .cachedRemoteHead)
        #expect(cachedLaunch.vml.contains("Server Updated Launch v2"))

        #expect(cachedError.source == .cachedRemoteHead)
        #expect(cachedError.presentation == .replace)
        #expect(cachedError.vml.contains("Server Updated Error v2"))

        // Kind never published by remote <head> still resolves cleanly from .bundled.
        #expect(fallbackConnecting.source == .bundled)

        // Opening an uncached tab offline renders the cached remote template cleanly.
        let session2 = try await engine2.openTab(url: homeURL)
        let session2FailedOffline = await Self.waitUntil { session2.lastNavigationFailure?.isOffline == true }
        #expect(session2FailedOffline == true)
        #expect(session2.hasRenderedBody == false)
        let offlineRenderer = ImageRenderer(
            content: FyreView(session: session2).frame(width: 360, height: 240)
        )
        #expect(offlineRenderer.cgImage != nil)

        // Clearing cached templates for the origin immediately falls back to .bundled and deletes disk file.
        engine2.lifecycleTemplates.clearCachedTemplates(forOrigin: origin)
        let revertedDisconnected = try #require(engine2.lifecycleTemplates.template(for: .disconnected, origin: origin))
        #expect(revertedDisconnected.source == .bundled)
        #expect(revertedDisconnected.vml.contains("Bundled Offline"))

        await engine2.lifecycleTemplates.flushPersistence()
        #expect(!FileManager.default.fileExists(atPath: expectedCacheFile.path))

        // A third engine launched on the same directory confirms cleared data is not resurrected.
        let store3 = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: tempDir
        )
        #expect(store3.template(for: .disconnected, origin: origin)?.source == .bundled)

        await engine2.shutdown()
    }

    // MARK: - 5. PWA Offline-First Cache Hit (No Forced Disconnected Screen)

    @Test("5. PWA offline-first cache hit renders connected body, forwards reachability to host, and does not force-reload on reconnect")
    @MainActor
    func pwaOfflineFirstCacheHitRendersWithoutForcedDisconnectedScreenOrAutoReload() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "pwa-offline-hit")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let host = LocalVMLMockHost()
        let notesURL = try #require(URL(string: "https://pwa.example.com/notes"))

        // Distinct live vs SW-cached VML so any unintended reload on reconnect is immediately caught.
        host.registerRoute(
            "/notes",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <VStack template="disconnected"><Text>Disconnected Screen</Text></VStack>
              </head>
              <body><VStack><Text>Live Server Notes</Text></VStack></body>
            </vml>
            """
        )
        host.registerOfflineCachedRoute(
            "/notes",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <VStack template="disconnected"><Text>Disconnected Screen</Text></VStack>
              </head>
              <body><VStack><Text>Cached Notes</Text></VStack></body>
            </vml>
            """
        )
        host.setSimulatedOffline(true)

        let store = FyreLifecycleTemplateStore(
            bundledTemplates: try Self.makeBundledTemplateSet(),
            cacheDirectory: tempDir
        )
        let engine = FyreEngine(host: host, lifecycleTemplateStore: store)
        let session = try await engine.openTab()
        let provider = LifecycleMockReachabilityProvider()
        let monitor = FyreReachabilityMonitor(provider: provider)

        #if os(macOS)
        await TestGlobalStateGate.withMainHostWindowIsolation {
            let rootView = FyreView(session: session)
                .fyreReachabilityMonitor(monitor)
                .frame(width: 420, height: 280)

            let (window, hosting) = Self.mountOffscreenWindow(
                rootView: rootView,
                size: CGSize(width: 420, height: 280)
            )
            defer {
                window.contentView = nil
                window.orderOut(nil)
            }

            // Mounting FyreView starts reachability lazily and forwards initial reachability to host.
            let monitorStarted = await Self.waitUntil { monitor.isMonitoring && provider.startCount == 1 }
            #expect(monitorStarted == true)

            // Transition OS reachability to .offline and verify forwarding to host (`navigator.onLine`).
            provider.emit(.offline)
            let offlineForwarded = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                hosting.layoutSubtreeIfNeeded()
                return !monitor.isConnected
                    && host.recordedReachabilityStates.contains { $0.isConnected == false }
            }
            #expect(offlineForwarded == true)

            // Navigate to SW-cached /notes while completely offline.
            session.navigate(to: notesURL)
            let notesRendered = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                hosting.layoutSubtreeIfNeeded()
                return session.hasRenderedBody
                    && Self.collectTextValues(in: session.store.root).contains("Cached Notes")
            }
            #expect(notesRendered == true)

            // PWA offline cache hit stays .connected — NO forced .disconnected screen!
            #expect(session.hasRenderedBody == true)
            #expect(session.connectionState == .connected)
            #expect(session.lastNavigationFailure == nil)
            #expect(host.recordedReachabilityStates.contains { $0.isConnected == false })

            let sequenceBeforeReconnect = session.store.lastSequence

            // Restore connectivity (.offline -> .connected): healthy PWA must NOT force-reload with default autoReloadOnReconnect == false.
            host.setSimulatedOffline(false)
            provider.emit(.connected(interfaceKind: .wifi))
            let reconnectedForwarded = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                hosting.layoutSubtreeIfNeeded()
                return monitor.isConnected
                    && monitor.reconnectRevision == 1
                    && host.recordedReachabilityStates.last?.isConnected == true
            }
            #expect(reconnectedForwarded == true)

            // Allow several run-loop ticks to confirm no spurious reload commit arrives.
            for _ in 0..<5 {
                Self.spinMainRunLoop(0.01)
                try? await Task.sleep(for: .milliseconds(10))
            }
            #expect(session.store.lastSequence == sequenceBeforeReconnect)
            #expect(Self.collectTextValues(in: session.store.root).contains("Cached Notes"))
            #expect(!Self.collectTextValues(in: session.store.root).contains("Live Server Notes"))
            #expect(FyreReconnectPolicy.handleReconnect(session: session, autoReloadOnReconnect: false) == false)
        }
        #else
        provider.emit(.offline)
        engine.setNetworkReachability(.offline)
        session.navigate(to: notesURL)
        let pwaLoaded = await Self.waitUntil { session.hasRenderedBody && session.connectionState == .connected }
        #expect(pwaLoaded == true)
        let offlineRecorded = await Self.waitUntil { host.recordedReachabilityStates.contains { $0.isConnected == false } }
        #expect(offlineRecorded == true)
        #expect(FyreReconnectPolicy.handleReconnect(session: session, autoReloadOnReconnect: false) == false)
        #endif

        await engine.lifecycleTemplates.flushPersistence()
        await engine.shutdown()
    }

    // MARK: - 6. PWA Offline Cache Miss Mid-Session (Overlay vs Replace Preserving FyreNodeStore)

    @Test("6. PWA offline cache miss mid-session preserves live FyreNodeStore underneath, renders overlay & replace, and retries on reconnect")
    @MainActor
    func pwaOfflineCacheMissMidSessionPreservesBodyAndRendersOverlayAndReplace() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "pwa-offline-miss")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let host = LocalVMLMockHost()
        let notesURL = try #require(URL(string: "https://pwa.example.com/notes"))
        let settingsURL = try #require(URL(string: "https://pwa.example.com/settings"))
        let origin = try #require(FyreLifecycleTemplateStore.originKey(for: notesURL))

        host.registerRoute(
            "/notes",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <VStack template="disconnected" presentation="overlay">
                  <Text context="errorMessage">Offline Banner Overlay</Text>
                  <Button action="retry">Retry</Button>
                </VStack>
              </head>
              <body>
                <VStack>
                  <Text id="notes-body">Saved Notes Body</Text>
                </VStack>
              </body>
            </vml>
            """
        )
        host.registerRoute(
            "/settings",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head></head>
              <body>
                <VStack>
                  <Text id="settings-body">Settings Loaded</Text>
                </VStack>
              </body>
            </vml>
            """
        )

        let store = FyreLifecycleTemplateStore(
            bundledTemplates: try Self.makeBundledTemplateSet(),
            cacheDirectory: tempDir
        )
        let engine = FyreEngine(host: host, lifecycleTemplateStore: store)
        let session = try await engine.openTab(url: notesURL)

        let notesLoaded = await Self.waitUntil { session.hasRenderedBody && session.connectionState == .connected }
        #expect(notesLoaded == true)
        let preservedRoot = try #require(session.store.root)
        let preservedSequence = session.store.lastSequence

        // Go offline and navigate to an uncached route /settings.
        host.setSimulatedOffline(true)
        session.navigate(to: settingsURL)

        let failedSettings = await Self.waitUntil {
            session.lastNavigationFailure?.url == settingsURL
        }
        #expect(failedSettings == true)
        #expect(session.lastNavigationFailure?.isOffline == true)
        #expect(session.lastFailedNavigationURL == settingsURL)
        if case let .disconnected(reason) = session.connectionState {
            #expect(reason?.isEmpty == false)
        } else {
            Issue.record("Expected .disconnected(reason:), got \(session.connectionState)")
        }

        // Previous <body> and live FyreNodeStore MUST remain completely intact underneath!
        #expect(session.hasRenderedBody == true)
        #expect(session.store.root === preservedRoot)
        #expect(session.store.lastSequence == preservedSequence)
        #expect(Self.collectTextValues(in: session.store.root).contains("Saved Notes Body"))

        // Render with presentation="overlay" in both FyreLifecycleTemplateView and FyreView.
        let overlayTemplate = try #require(engine.lifecycleTemplates.template(for: .disconnected, origin: origin))
        #expect(overlayTemplate.presentation == .overlay)

        let overlayTemplateRenderer = ImageRenderer(
            content: FyreLifecycleTemplateView(
                template: overlayTemplate,
                engine: engine,
                session: session,
                hasRenderedBody: true,
                context: FyreLifecycleRenderContext(
                    errorMessage: session.lastNavigationFailure?.message,
                    statusCode: nil,
                    url: settingsURL
                ),
                onAction: { _ in }
            )
            .frame(width: 380, height: 260)
        )
        #expect(overlayTemplateRenderer.cgImage != nil)

        let overlayFyreRenderer = ImageRenderer(
            content: FyreView(session: session).frame(width: 380, height: 260)
        )
        #expect(overlayFyreRenderer.cgImage != nil)

        // Switch disconnected template to presentation="replace" and verify rendering + store preservation.
        let replaceSet = try FyreLifecycleTemplateSet(
            vml: """
            <VStack template="disconnected" presentation="replace">
              <Text context="errorMessage">Full Screen Offline Replace</Text>
              <Button action="retry">Try Again</Button>
            </VStack>
            """,
            source: .liveRemoteHead
        )
        engine.lifecycleTemplates.updateRemoteTemplates(replaceSet, forOrigin: origin)

        let replaceTemplate = try #require(engine.lifecycleTemplates.template(for: .disconnected, origin: origin))
        #expect(replaceTemplate.presentation == .replace)
        #expect(session.store.root === preservedRoot)

        let replaceTemplateRenderer = ImageRenderer(
            content: FyreLifecycleTemplateView(
                template: replaceTemplate,
                engine: engine,
                session: session,
                hasRenderedBody: true,
                context: FyreLifecycleRenderContext(
                    errorMessage: session.lastNavigationFailure?.message,
                    statusCode: nil,
                    url: settingsURL
                ),
                onAction: { _ in }
            )
            .frame(width: 380, height: 260)
        )
        #expect(replaceTemplateRenderer.cgImage != nil)

        let replaceFyreRenderer = ImageRenderer(
            content: FyreView(session: session).frame(width: 380, height: 260)
        )
        #expect(replaceFyreRenderer.cgImage != nil)
        #expect(session.store.root === preservedRoot)

        // Connectivity returns: handleReconnect(autoReloadOnReconnect: false) MUST still retry /settings!
        host.setSimulatedOffline(false)
        let didRetry = FyreReconnectPolicy.handleReconnect(
            session: session,
            autoReloadOnReconnect: false
        )
        #expect(didRetry == true)

        let settingsLoaded = await Self.waitUntil {
            session.connectionState == .connected
                && session.lastNavigationFailure == nil
                && Self.collectTextValues(in: session.store.root).contains("Settings Loaded")
        }
        #expect(settingsLoaded == true)
        #expect(session.lastFailedNavigationURL == nil)

        await engine.lifecycleTemplates.flushPersistence()
        await engine.shutdown()
    }

    // MARK: - 7. Server HTTP 500/503 Error & Dynamic Context Injection

    @Test("7. Server HTTP 503 failure transitions to .error and injects context errorMessage/statusCode/failedURL with fallbacks")
    @MainActor
    func serverHTTPErrorAndDynamicContextInjection() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "http-error-context")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let host = LocalVMLMockHost()
        let boomURL = try #require(URL(string: "https://api.example.com/boom"))
        host.registerFailingRoute(
            "/boom",
            statusCode: 503,
            message: "Service Temporarily Unavailable",
            isOffline: false
        )

        let errorTemplateVML = """
        <VStack template="error">
          <Text id="msg" context="errorMessage">Fallback</Text>
          <Text id="code" context="statusCode">0</Text>
          <Text id="url" context="failedURL">No URL</Text>
        </VStack>
        """
        let bundledErrorSet = try FyreLifecycleTemplateSet(vml: errorTemplateVML, source: .bundled)
        let errorTemplate = try #require(bundledErrorSet[.error])

        let store = FyreLifecycleTemplateStore(
            bundledTemplates: bundledErrorSet,
            cacheDirectory: tempDir
        )
        let engine = FyreEngine(host: host, lifecycleTemplateStore: store)
        let session = try await engine.openTab(url: boomURL)

        let expectedFailure = FyreNavigationFailure(
            url: boomURL,
            message: "Service Temporarily Unavailable",
            statusCode: 503,
            isOffline: false
        )
        let errored = await Self.waitUntil {
            session.connectionState == .error(expectedFailure)
        }
        #expect(errored == true)
        #expect(session.lastNavigationFailure == expectedFailure)
        #expect(session.lastNavigationError == "Service Temporarily Unavailable")
        #expect(session.lastFailedNavigationURL == boomURL)

        // Materialize with populated live error context.
        let populatedContext = FyreLifecycleRenderContext(
            errorMessage: expectedFailure.message,
            statusCode: expectedFailure.statusCode,
            url: expectedFailure.url
        )
        let populatedSubtree = FyreLifecycleTemplateView.contextualSubtree(
            for: errorTemplate,
            context: populatedContext
        )

        #expect(populatedSubtree.attributes["template"] == nil)
        #expect(populatedSubtree.attributes["errorMessage"] == "Service Temporarily Unavailable")
        #expect(populatedSubtree.attributes["statusCode"] == "503")
        #expect(populatedSubtree.attributes["failedURL"] == boomURL.absoluteString)

        let msgNode = try #require(Self.findSubtreeNode(in: populatedSubtree) { $0.attributes["id"] == "msg" })
        let codeNode = try #require(Self.findSubtreeNode(in: populatedSubtree) { $0.attributes["id"] == "code" })
        let urlNode = try #require(Self.findSubtreeNode(in: populatedSubtree) { $0.attributes["id"] == "url" })
        #expect(Self.collectTextValues(in: msgNode) == ["Service Temporarily Unavailable"])
        #expect(Self.collectTextValues(in: codeNode) == ["503"])
        #expect(Self.collectTextValues(in: urlNode) == [boomURL.absoluteString])

        // All assigned IDs in the cloned subtree must be unique and non-zero.
        let populatedIDs = Self.collectAllNodeIDs(in: populatedSubtree)
        #expect(Set(populatedIDs).count == populatedIDs.count)
        #expect(!populatedIDs.contains(0))

        // Materialize with nil context fields -> fallback text children must be preserved verbatim.
        let nilContextSubtree = FyreLifecycleTemplateView.contextualSubtree(
            for: errorTemplate,
            context: FyreLifecycleRenderContext(errorMessage: nil, statusCode: nil, url: nil)
        )
        #expect(nilContextSubtree.attributes["errorMessage"] == nil)
        #expect(nilContextSubtree.attributes["statusCode"] == nil)
        #expect(nilContextSubtree.attributes["failedURL"] == nil)

        let fallbackMsgNode = try #require(Self.findSubtreeNode(in: nilContextSubtree) { $0.attributes["id"] == "msg" })
        let fallbackCodeNode = try #require(Self.findSubtreeNode(in: nilContextSubtree) { $0.attributes["id"] == "code" })
        let fallbackURLNode = try #require(Self.findSubtreeNode(in: nilContextSubtree) { $0.attributes["id"] == "url" })
        #expect(Self.collectTextValues(in: fallbackMsgNode) == ["Fallback"])
        #expect(Self.collectTextValues(in: fallbackCodeNode) == ["0"])
        #expect(Self.collectTextValues(in: fallbackURLNode) == ["No URL"])

        // Original stored template subtree remains immutable.
        let originalMsgNode = try #require(Self.findSubtreeNode(in: errorTemplate.subtree) { $0.attributes["id"] == "msg" })
        #expect(Self.collectTextValues(in: originalMsgNode) == ["Fallback"])

        // Render both FyreLifecycleTemplateView and FyreView(session:) via ImageRenderer.
        let templateRenderer = ImageRenderer(
            content: FyreLifecycleTemplateView(
                template: errorTemplate,
                engine: engine,
                session: session,
                hasRenderedBody: false,
                context: populatedContext,
                onAction: { _ in }
            )
            .frame(width: 380, height: 240)
        )
        #expect(templateRenderer.cgImage != nil)

        let fyreRenderer = ImageRenderer(
            content: FyreView(session: session).frame(width: 380, height: 240)
        )
        #expect(fyreRenderer.cgImage != nil)

        await engine.shutdown()
    }

    // MARK: - 8. Offline Local <Button action="retry" | "reload" | "back"> Without JS/Server

    @Test("8. Lifecycle Button action=retry|reload|back invokes local handler without host activate, while normal buttons still dispatch activate")
    @MainActor
    func offlineLocalButtonActionsInvokeHandlerAndNormalButtonsStillActivateHost() async throws {
        // 1. Verify FyreLifecycleLocalAction raw parsing and default environment value.
        #expect(FyreLifecycleLocalAction(rawValue: "retry") == .retry)
        #expect(FyreLifecycleLocalAction(rawValue: "reload") == .reload)
        #expect(FyreLifecycleLocalAction(rawValue: "back") == .back)
        #expect(FyreLifecycleLocalAction(rawValue: "custom") == nil)
        #expect(EnvironmentValues().fyreLifecycleActionHandler == nil)

        let host = LocalVMLMockHost()
        let recordedActivations = Mutex<[FyreNodeID]>([])
        host.onInput { _, _, event in
            if case let .activate(nodeID) = event {
                recordedActivations.withLock { $0.append(nodeID) }
            }
        }

        let lifecycleButtonsVML = """
        <VStack template="disconnected" spacing="0">
          <Button action="retry" style="frame(width: 240, height: 60)">Retry</Button>
          <Button action="reload" style="frame(width: 240, height: 60)">Reload</Button>
          <Button action="back" style="frame(width: 240, height: 60)">Back</Button>
        </VStack>
        """
        let templateSet = try FyreLifecycleTemplateSet(vml: lifecycleButtonsVML, source: .bundled)
        let disconnectedTemplate = try #require(templateSet[.disconnected])

        let engine = FyreEngine(
            host: host,
            lifecycleTemplateStore: FyreLifecycleTemplateStore(
                bundledTemplates: templateSet,
                cacheDirectory: nil
            )
        )
        let session = try await engine.openTab()

        // Cross-platform ImageRenderer sanity check for the lifecycle button template.
        let staticRenderer = ImageRenderer(
            content: FyreLifecycleTemplateView(
                template: disconnectedTemplate,
                engine: engine,
                session: session,
                hasRenderedBody: false,
                onAction: { _ in }
            )
            .frame(width: 300, height: 240)
        )
        #expect(staticRenderer.cgImage != nil)

        #if os(macOS)
        try await TestGlobalStateGate.withMainHostWindowIsolation {
            // Part A: Inside FyreLifecycleTemplateView (fyreLifecycleActionHandler != nil),
            // clicking Retry, Reload, and Back invokes onAction locally with ZERO host activate events.
            var receivedActions: [FyreLifecycleLocalAction] = []
            let windowSize = CGSize(width: 300, height: 180)
            let templateView = FyreLifecycleTemplateView(
                template: disconnectedTemplate,
                engine: engine,
                session: session,
                hasRenderedBody: false,
                onAction: { action in
                    receivedActions.append(action)
                }
            )
            .frame(width: windowSize.width, height: windowSize.height)

            let (lifecycleWindow, lifecycleHosting) = Self.mountOffscreenWindow(
                rootView: templateView,
                size: windowSize
            )
            defer {
                lifecycleWindow.contentView = nil
                lifecycleWindow.orderOut(nil)
            }
            Self.spinMainRunLoop(0.03)
            lifecycleHosting.layoutSubtreeIfNeeded()

            // Three stacked 240x60 buttons centered inside 300x180 sit at y=0..60, y=60..120, y=120..180
            // in content-view coordinates (origin top-left of contentView).
            let retryRect = CGRect(x: 30, y: 0, width: 240, height: 60)
            let reloadRect = CGRect(x: 30, y: 60, width: 240, height: 60)
            let backRect = CGRect(x: 30, y: 120, width: 240, height: 60)

            #expect(Self.clickContentPoint(in: lifecycleWindow, contentFrame: retryRect) == true)
            Self.spinMainRunLoop(0.02)
            #expect(Self.clickContentPoint(in: lifecycleWindow, contentFrame: reloadRect) == true)
            Self.spinMainRunLoop(0.02)
            #expect(Self.clickContentPoint(in: lifecycleWindow, contentFrame: backRect) == true)
            Self.spinMainRunLoop(0.02)

            let actionsReceived = await Self.waitUntil {
                receivedActions.count == 3
            }
            #expect(actionsReceived == true)
            #expect(receivedActions == [.retry, .reload, .back])
            #expect(recordedActivations.withLock { $0 }.isEmpty)

            lifecycleWindow.contentView = nil
            lifecycleWindow.orderOut(nil)

            // Part B: End-to-end offline FyreView(session:) Retry button recovers a failed navigation
            // via FyreRootDocumentView's local action handler without JS/server round-trip.
            let retryTargetURL = try #require(URL(string: "https://app.example.com/recovered"))
            host.registerRoute(
                "/recovered",
                vml: """
                <!doctype swiftui+vml>
                <vml>
                  <head></head>
                  <body><VStack><Text>Recovered Successfully</Text></VStack></body>
                </vml>
                """
            )
            host.setSimulatedOffline(true)
            let offlineSession = try await engine.openTab(url: retryTargetURL)
            let offlineFailed = await Self.waitUntil {
                offlineSession.lastNavigationFailure?.isOffline == true
            }
            #expect(offlineFailed == true)

            let (retryWindow, retryHosting) = Self.mountOffscreenWindow(
                rootView: FyreView(session: offlineSession).frame(width: windowSize.width, height: windowSize.height),
                size: windowSize
            )
            defer {
                retryWindow.contentView = nil
                retryWindow.orderOut(nil)
            }
            Self.spinMainRunLoop(0.03)
            retryHosting.layoutSubtreeIfNeeded()

            // Restore network and click the local <Button action="retry"> inside the mounted offline template.
            host.setSimulatedOffline(false)
            #expect(Self.clickContentPoint(in: retryWindow, contentFrame: retryRect) == true)
            let recovered = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                retryHosting.layoutSubtreeIfNeeded()
                return offlineSession.hasRenderedBody
                    && offlineSession.connectionState == .connected
                    && Self.collectTextValues(in: offlineSession.store.root).contains("Recovered Successfully")
            }
            #expect(recovered == true)
            #expect(recordedActivations.withLock { $0 }.isEmpty)

            retryWindow.contentView = nil
            retryWindow.orderOut(nil)

            // Part C: Outside lifecycle templates (fyreLifecycleActionHandler == nil),
            // a normal <Button action="retry"> in <body> MUST dispatch normal .activate(nodeID:) to the host.
            let bodyURL = try #require(URL(string: "https://app.example.com/normal-button"))
            host.registerRoute(
                "/normal-button",
                vml: """
                <!doctype swiftui+vml>
                <vml>
                  <head></head>
                  <body>
                    <VStack>
                      <Button id="normal-retry" action="retry" style="frame(width: 200, height: 60)">Normal Retry</Button>
                    </VStack>
                  </body>
                </vml>
                """
            )
            session.navigate(to: bodyURL)
            let normalButtonRendered = await Self.waitUntil {
                session.hasRenderedBody
                    && Self.findLiveNode(in: session.store.root) { $0.explicitID == "normal-retry" } != nil
            }
            #expect(normalButtonRendered == true)

            let buttonNode = try #require(
                Self.findLiveNode(in: session.store.root) { $0.explicitID == "normal-retry" }
            )

            let (bodyWindow, bodyHosting) = Self.mountOffscreenWindow(
                rootView: FyreView(session: session).frame(width: 300, height: 200),
                size: CGSize(width: 300, height: 200)
            )
            defer {
                bodyWindow.contentView = nil
                bodyWindow.orderOut(nil)
            }

            let buttonLaidOut = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                bodyHosting.layoutSubtreeIfNeeded()
                guard let box = session.geometry.layoutBox(for: buttonNode.id) else { return false }
                return box.width > 0 && box.height > 0
            }
            #expect(buttonLaidOut == true)

            let box = try #require(session.geometry.layoutBox(for: buttonNode.id))
            let buttonFrame = CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
            #expect(Self.clickViewPoint(in: bodyWindow, globalFrame: buttonFrame) == true)

            let activated = await Self.waitUntil {
                Self.spinMainRunLoop(0.01)
                return recordedActivations.withLock { $0.contains(buttonNode.id) }
            }
            #expect(activated == true)
        }
        #endif

        await engine.shutdown()
    }

    // MARK: - 9. Host-Driven Transport Disconnect (`simulateConnectionState`)

    @Test("9. Host-driven simulateConnectionState mirrors connecting -> disconnected -> connected while keeping store.root alive")
    @MainActor
    func hostDrivenTransportDisconnectMirrorsConnectionStatePreservingStoreRoot() async throws {
        let host = LocalVMLMockHost()
        let liveURL = try #require(URL(string: "https://live.example.com/feed"))
        host.registerRoute(
            "/feed",
            vml: """
            <!doctype swiftui+vml>
            <vml>
              <head>
                <VStack template="disconnected" presentation="overlay">
                  <Text context="errorMessage">Reconnecting...</Text>
                </VStack>
              </head>
              <body>
                <VStack>
                  <Text id="feed-item">Live Feed Item</Text>
                </VStack>
              </body>
            </vml>
            """
        )

        let engine = FyreEngine(
            host: host,
            lifecycleTemplateStore: FyreLifecycleTemplateStore(
                bundledTemplates: try Self.makeBundledTemplateSet(),
                cacheDirectory: nil
            )
        )
        let session = try await engine.openTab(url: liveURL)

        let feedLoaded = await Self.waitUntil { session.hasRenderedBody && session.connectionState == .connected }
        #expect(feedLoaded == true)
        let liveRoot = try #require(session.store.root)
        let liveSequence = session.store.lastSequence

        // .connected -> .connecting
        host.simulateConnectionState(tabID: session.id, state: .connecting)
        let reachedConnecting = await Self.waitUntil { session.connectionState == .connecting }
        #expect(reachedConnecting == true)
        #expect(session.hasRenderedBody == true)
        #expect(session.store.root === liveRoot)
        #expect(session.store.lastSequence == liveSequence)

        // .connecting -> .disconnected(reason: "Socket closed")
        host.simulateConnectionState(tabID: session.id, state: .disconnected(reason: "Socket closed"))
        let reachedDisconnected = await Self.waitUntil { session.connectionState == .disconnected(reason: "Socket closed") }
        #expect(reachedDisconnected == true)
        #expect(session.hasRenderedBody == true)
        #expect(session.store.root === liveRoot)
        #expect(session.store.lastSequence == liveSequence)

        // Overlay renders cleanly while disconnected with live DOM preserved.
        let disconnectedRenderer = ImageRenderer(
            content: FyreView(session: session).frame(width: 380, height: 240)
        )
        #expect(disconnectedRenderer.cgImage != nil)

        // .disconnected -> .connected
        host.simulateConnectionState(tabID: session.id, state: .connected)
        let reachedConnected = await Self.waitUntil { session.connectionState == .connected }
        #expect(reachedConnected == true)
        #expect(session.hasRenderedBody == true)
        #expect(session.store.root === liveRoot)
        #expect(session.store.lastSequence == liveSequence)
        #expect(Self.collectTextValues(in: session.store.root).contains("Live Feed Item"))

        // Host-driven .error(failure) also mirrors failure fields while keeping liveRoot alive.
        let transportFailure = FyreNavigationFailure(
            url: liveURL,
            message: "Upstream 502",
            statusCode: 502,
            isOffline: false
        )
        host.simulateConnectionState(tabID: session.id, state: .error(transportFailure))
        let reachedError = await Self.waitUntil { session.connectionState == .error(transportFailure) }
        #expect(reachedError == true)
        #expect(session.lastNavigationFailure == transportFailure)
        #expect(session.store.root === liveRoot)

        await engine.shutdown()
    }

    // MARK: - 10. Disk Cache Security & Resilience

    @Test("10. Disk cache safely ignores corrupt JSON, wrong schemaVersion, mismatched origin, oversized files, and non-regular entries")
    @MainActor
    func diskCacheSecurityAndResilienceIgnoresCorruptInvalidAndOversizedFiles() async throws {
        let tempDir = try Self.makeIsolatedTempDirectory(label: "cache-security")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bundledSet = try Self.makeBundledTemplateSet()

        // 1. Corrupt JSON file.
        let corruptOrigin = "https://corrupt.example.com"
        let corruptFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: corruptOrigin, in: tempDir)
        try Data("{this is not valid json".utf8).write(to: corruptFile, options: [.atomic])

        // 2. Wrong schemaVersion (99).
        let wrongVersionOrigin = "https://schema99.example.com"
        let wrongVersionFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: wrongVersionOrigin, in: tempDir)
        let wrongVersionJSON = """
        {
          "origin": "\(wrongVersionOrigin)",
          "schemaVersion": 99,
          "templates": {
            "disconnected": "<VStack template=\\"disconnected\\"><Text>Poisoned Schema</Text></VStack>"
          },
          "updatedAt": 0
        }
        """
        try Data(wrongVersionJSON.utf8).write(to: wrongVersionFile, options: [.atomic])

        // 3. Mismatched origin inside JSON vs requested origin filename hash.
        let victimOrigin = "https://victim.example.com"
        let victimFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: victimOrigin, in: tempDir)
        let mismatchedOriginJSON = """
        {
          "origin": "https://attacker.example.com",
          "schemaVersion": 1,
          "templates": {
            "disconnected": "<VStack template=\\"disconnected\\"><Text>Cross Origin Spoof</Text></VStack>"
          },
          "updatedAt": 0
        }
        """
        try Data(mismatchedOriginJSON.utf8).write(to: victimFile, options: [.atomic])

        // 4. Oversized (> 128 KB) file.
        let oversizedOrigin = "https://oversized.example.com"
        let oversizedFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: oversizedOrigin, in: tempDir)
        let hugePadding = String(repeating: "X", count: FyreLifecycleTemplateStore.maxOriginCacheBytes + 4_096)
        let oversizedJSON = """
        {
          "origin": "\(oversizedOrigin)",
          "schemaVersion": 1,
          "templates": {
            "disconnected": "<VStack template=\\"disconnected\\"><Text>\(hugePadding)</Text></VStack>"
          },
          "updatedAt": 0
        }
        """
        let oversizedData = Data(oversizedJSON.utf8)
        #expect(oversizedData.count > FyreLifecycleTemplateStore.maxOriginCacheBytes)
        try oversizedData.write(to: oversizedFile, options: [.atomic])

        // 5. Non-regular directory placed where a cache JSON file is expected.
        let directoryOrigin = "https://directory.example.com"
        let directoryFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: directoryOrigin, in: tempDir)
        try FileManager.default.createDirectory(at: directoryFile, withIntermediateDirectories: true)

        // 6. Partially corrupt VML inside valid schema v1 JSON: malformed entry ignored, valid sibling kept.
        let partialOrigin = "https://partial.example.com"
        let partialFile = FyreLifecycleTemplateStore.cacheFileURL(forOrigin: partialOrigin, in: tempDir)
        let partialJSON = """
        {
          "origin": "\(partialOrigin)",
          "schemaVersion": 1,
          "templates": {
            "disconnected": "<VStack template=\\"disconnected\\"><Unclosed>",
            "error": "<VStack template=\\"error\\"><Text>Valid Cached Error</Text></VStack>"
          },
          "updatedAt": 0
        }
        """
        try Data(partialJSON.utf8).write(to: partialFile, options: [.atomic])

        let store = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: tempDir
        )

        // Every hostile/invalid cache entry must be ignored safely and fall back to .bundled with zero crashes.
        for hostileOrigin in [corruptOrigin, wrongVersionOrigin, victimOrigin, oversizedOrigin, directoryOrigin] {
            store.preloadOrigin(hostileOrigin)
            let resolved = try #require(store.template(for: .disconnected, origin: hostileOrigin))
            #expect(resolved.source == .bundled)
            #expect(resolved.vml.contains("Bundled Offline"))
        }

        // Partial recovery: malformed disconnected falls back to .bundled while valid error loads from .cachedRemoteHead.
        store.preloadOrigin(partialOrigin)
        let partialDisconnected = try #require(store.template(for: .disconnected, origin: partialOrigin))
        let partialError = try #require(store.template(for: .error, origin: partialOrigin))
        #expect(partialDisconnected.source == .bundled)
        #expect(partialError.source == .cachedRemoteHead)
        #expect(partialError.vml.contains("Valid Cached Error"))

        // Verify originKey normalization edge cases.
        #expect(
            FyreLifecycleTemplateStore.originKey(for: URL(string: "HTTPS://APP.EXAMPLE.COM:443/path?a=1"))
                == "https://app.example.com"
        )
        #expect(
            FyreLifecycleTemplateStore.originKey(for: URL(string: "http://LOCALHOST:80/index"))
                == "http://localhost"
        )
        #expect(
            FyreLifecycleTemplateStore.originKey(for: URL(string: "https://app.example.com:8443/api"))
                == "https://app.example.com:8443"
        )
        #expect(FyreLifecycleTemplateStore.originKey(for: URL(string: "about:blank")) == nil)
        #expect(FyreLifecycleTemplateStore.originKey(for: nil) == nil)

        // Verify LRU directory pruning caps cached files on disk at maxCachedOrigins (32).
        let pruneDir = try Self.makeIsolatedTempDirectory(label: "cache-prune")
        defer { try? FileManager.default.removeItem(at: pruneDir) }

        let pruneStore = FyreLifecycleTemplateStore(
            bundledTemplates: bundledSet,
            cacheDirectory: pruneDir
        )
        let singleTemplate = try FyreLifecycleTemplateSet(
            vml: #"<VStack template="disconnected"><Text>Cached</Text></VStack>"#,
            source: .liveRemoteHead
        )
        for index in 1...(FyreLifecycleTemplateStore.maxCachedOrigins + 3) {
            pruneStore.updateRemoteTemplates(singleTemplate, forOrigin: "https://origin-\(index).example.com")
        }
        await pruneStore.flushPersistence()

        let jsonFiles = try FileManager.default
            .contentsOfDirectory(at: pruneDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" }
        #expect(jsonFiles.count <= FyreLifecycleTemplateStore.maxCachedOrigins)

        // Verify clearAllCachedTemplates wipes every persisted origin file.
        pruneStore.clearAllCachedTemplates()
        await pruneStore.flushPersistence()
        let remainingFiles = try FileManager.default
            .contentsOfDirectory(at: pruneDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" }
        #expect(remainingFiles.isEmpty)
    }
}

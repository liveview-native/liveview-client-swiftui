import CoreText
import CryptoKit
import Foundation
import Observation
import os
import Synchronization
import FyreBridge

/// Errors raised when fetching or registering custom fonts with CoreText via ``FyreFontRegistry``.
public enum FyreFontRegistrationError: Error, LocalizedError, Sendable, Equatable {
    case invalidFileURL(URL)
    case emptyData
    case dataTooLarge(limitBytes: Int)
    case invalidFontData
    case registrationFailed(String)
    case unsupportedScheme(String)
    case invalidHTTPStatus(Int)
    case unsupportedFormat(String)
    case transportFailed(String)
    case missingSourceURL

    public var errorDescription: String? {
        switch self {
        case .invalidFileURL(let url):
            return "Font URL '\(url.absoluteString)' must be an existing local file URL."
        case .emptyData:
            return "Font data is empty."
        case .dataTooLarge(let limitBytes):
            return "Font data exceeded the maximum allowed size (\(limitBytes) bytes)."
        case .invalidFontData:
            return "Data does not contain valid CoreText font descriptors."
        case .registrationFailed(let reason):
            return "CoreText font registration failed: \(reason)"
        case .unsupportedScheme(let scheme):
            return "Unsupported font URL scheme '\(scheme)'."
        case .invalidHTTPStatus(let status):
            return "Remote font request failed with HTTP status \(status)."
        case .unsupportedFormat(let format):
            return "CoreText cannot register \(format) directly; raw SFNT (.ttf, .otf, .ttc) bytes are required."
        case .transportFailed(let message):
            return "Remote font download failed: \(message)"
        case .missingSourceURL:
            return "Font face descriptor has neither raw data nor a source URL."
        }
    }
}

/// Metadata describing a custom font registered in the current process.
public struct FyreRegisteredFont: Sendable, Equatable {
    public let familyNames: [String]
    public let postScriptNames: [String]
    public let fileURL: URL

    public init(familyNames: [String], postScriptNames: [String], fileURL: URL) {
        self.familyNames = familyNames
        self.postScriptNames = postScriptNames
        self.fileURL = fileURL
    }
}

/// Loading lifecycle state for a declared remote font family.
public enum FyreFontLoadState: Sendable, Equatable {
    case idle
    case loading(display: FyreFontDisplay)
    case loaded
    case failed(String)
}

/// Resolution result mapping a CSS/VML custom font request to a CoreText font name.
public struct FyreResolvedCustomFont: Sendable, Equatable {
    /// PostScript or family name to pass to `SwiftUI.Font.custom(_:...)`.
    public let coreTextName: String
    /// Whether an explicit CSS `@font-face` / `<FontFace>` alias matched.
    public let matchedAlias: Bool
    /// Whether the matched alias already encodes the requested weight (avoiding synthetic re-bolding).
    public let matchedWeight: Bool
    /// Whether the matched alias already encodes the requested slanted style.
    public let matchedItalic: Bool
    /// Whether `font-display: block` is currently hiding fallback text during the block period.
    public let shouldHideForBlockDisplay: Bool

    public init(
        coreTextName: String,
        matchedAlias: Bool,
        matchedWeight: Bool,
        matchedItalic: Bool,
        shouldHideForBlockDisplay: Bool
    ) {
        self.coreTextName = coreTextName
        self.matchedAlias = matchedAlias
        self.matchedWeight = matchedWeight
        self.matchedItalic = matchedItalic
        self.shouldHideForBlockDisplay = shouldHideForBlockDisplay
    }
}

/// Persistent disk cache and download limits for remote web fonts.
public struct FyreFontCacheConfiguration: Sendable, Equatable {
    public var cacheDirectory: URL?
    public var maxDiskBytes: Int
    public var maxDiskEntries: Int
    public var maxDownloadBytes: Int
    public var blockDisplayTimeout: Duration

    public static var `default`: FyreFontCacheConfiguration {
        #if os(watchOS)
        return FyreFontCacheConfiguration(
            cacheDirectory: nil,
            maxDiskBytes: 16 * 1024 * 1024,
            maxDiskEntries: 16,
            maxDownloadBytes: FyreFontRegistry.maxFontBytes,
            blockDisplayTimeout: .seconds(3)
        )
        #else
        return FyreFontCacheConfiguration(
            cacheDirectory: nil,
            maxDiskBytes: 64 * 1024 * 1024,
            maxDiskEntries: 64,
            maxDownloadBytes: FyreFontRegistry.maxFontBytes,
            blockDisplayTimeout: .seconds(3)
        )
        #endif
    }

    public init(
        cacheDirectory: URL? = nil,
        maxDiskBytes: Int = 64 * 1024 * 1024,
        maxDiskEntries: Int = 64,
        maxDownloadBytes: Int = FyreFontRegistry.maxFontBytes,
        blockDisplayTimeout: Duration = .seconds(3)
    ) {
        self.cacheDirectory = cacheDirectory
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.maxDiskEntries = max(0, maxDiskEntries)
        self.maxDownloadBytes = max(1, maxDownloadBytes)
        self.blockDisplayTimeout = max(.zero, blockDisplayTimeout)
    }
}

/// Default `URLSession`-backed ``FyreFontResourceFetcher`` enforcing `http`/`https` allowlisting
/// (including across redirects), HTTP 2xx validation, streaming byte caps, and prompt task cancellation.
public final class FyreDefaultFontFetcher: FyreFontResourceFetcher, Sendable {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    private static let sharedClient: StreamingClient = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 6
        return StreamingClient(configuration: config, ownsSession: false)
    }()

    private let client: StreamingClient

    public init() {
        self.client = Self.sharedClient
    }

    public init(configuration: URLSessionConfiguration) {
        self.client = StreamingClient(configuration: configuration, ownsSession: true)
    }

    public func fetchFontData(from url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse {
        let scheme = url.scheme?.lowercased() ?? ""
        guard Self.allowedSchemes.contains(scheme) else {
            throw FyreFontRegistrationError.unsupportedScheme(scheme)
        }
        guard maxBytes > 0 else {
            throw FyreFontRegistrationError.dataTooLarge(limitBytes: 0)
        }
        return try await client.fetch(url: url, maxBytes: maxBytes)
    }

    private final class StreamingClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private struct ActiveTransfer {
            let maxBytes: Int
            var statusCode: Int?
            var mimeType: String?
            var eTag: String?
            var data: Data = Data()
            var failure: (any Error)?
            var continuation: CheckedContinuation<FyreFontFetchResponse, any Error>?
        }

        private let lock = Mutex<[Int: ActiveTransfer]>([:])
        private let ownsSession: Bool
        private var session: URLSession!

        init(configuration: URLSessionConfiguration, ownsSession: Bool) {
            self.ownsSession = ownsSession
            super.init()
            let queue = OperationQueue()
            queue.name = "dev.fyre.crane.font-fetcher"
            queue.maxConcurrentOperationCount = 4
            self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        }

        deinit {
            if ownsSession {
                session?.invalidateAndCancel()
            }
        }

        func fetch(url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse {
            try Task.checkCancellation()

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.cachePolicy = .useProtocolCachePolicy
            request.setValue("font/ttf, font/otf, font/sfnt, font/collection, application/octet-stream;q=0.5", forHTTPHeaderField: "Accept")

            let task = session.dataTask(with: request)
            let taskID = task.taskIdentifier

            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let shouldCancelNow: Bool = lock.withLock { transfers in
                        if Task.isCancelled {
                            return true
                        }
                        transfers[taskID] = ActiveTransfer(
                            maxBytes: maxBytes,
                            continuation: continuation
                        )
                        return false
                    }
                    if shouldCancelNow {
                        task.cancel()
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    task.resume()
                }
            } onCancel: {
                let pending: CheckedContinuation<FyreFontFetchResponse, any Error>? = lock.withLock { transfers in
                    guard var entry = transfers.removeValue(forKey: taskID) else {
                        return nil
                    }
                    let cont = entry.continuation
                    entry.continuation = nil
                    return cont
                }
                task.cancel()
                pending?.resume(throwing: CancellationError())
            }
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            let scheme = request.url?.scheme?.lowercased() ?? ""
            guard FyreDefaultFontFetcher.allowedSchemes.contains(scheme) else {
                lock.withLock { transfers in
                    guard var entry = transfers[task.taskIdentifier] else { return }
                    entry.failure = FyreFontRegistrationError.unsupportedScheme(scheme)
                    transfers[task.taskIdentifier] = entry
                }
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            let taskID = dataTask.taskIdentifier
            var disposition: URLSession.ResponseDisposition = .allow

            lock.withLock { transfers in
                guard var entry = transfers[taskID] else {
                    disposition = .cancel
                    return
                }
                if let http = response as? HTTPURLResponse {
                    entry.statusCode = http.statusCode
                    entry.eTag = http.value(forHTTPHeaderField: "ETag")
                    if !(200..<300).contains(http.statusCode) {
                        entry.failure = FyreFontRegistrationError.invalidHTTPStatus(http.statusCode)
                        transfers[taskID] = entry
                        disposition = .cancel
                        return
                    }
                }
                if response.expectedContentLength > 0,
                   response.expectedContentLength > Int64(entry.maxBytes) {
                    entry.failure = FyreFontRegistrationError.dataTooLarge(limitBytes: entry.maxBytes)
                    transfers[taskID] = entry
                    disposition = .cancel
                    return
                }
                entry.mimeType = response.mimeType
                if response.expectedContentLength > 0,
                   response.expectedContentLength <= Int64(min(entry.maxBytes, 4 * 1024 * 1024)) {
                    entry.data.reserveCapacity(Int(response.expectedContentLength))
                }
                transfers[taskID] = entry
            }

            completionHandler(disposition)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive data: Data
        ) {
            let taskID = dataTask.taskIdentifier
            let exceeded: Bool = lock.withLock { transfers in
                guard var entry = transfers[taskID] else {
                    return true
                }
                let projected = entry.data.count.addingReportingOverflow(data.count)
                if projected.overflow || projected.partialValue > entry.maxBytes {
                    entry.failure = FyreFontRegistrationError.dataTooLarge(limitBytes: entry.maxBytes)
                    entry.data.removeAll(keepingCapacity: false)
                    transfers[taskID] = entry
                    return true
                }
                entry.data.append(data)
                transfers[taskID] = entry
                return false
            }
            if exceeded {
                dataTask.cancel()
            }
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            didCompleteWithError error: (any Error)?
        ) {
            let taskID = task.taskIdentifier
            let entry = lock.withLock { transfers in
                transfers.removeValue(forKey: taskID)
            }
            guard let entry, let continuation = entry.continuation else {
                return
            }

            if let explicitFailure = entry.failure {
                continuation.resume(throwing: explicitFailure)
                return
            }
            if let error {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: FyreFontRegistrationError.transportFailed(error.localizedDescription))
                }
                return
            }
            if entry.data.isEmpty {
                continuation.resume(throwing: FyreFontRegistrationError.emptyData)
                return
            }

            continuation.resume(
                returning: FyreFontFetchResponse(
                    data: entry.data,
                    mimeType: entry.mimeType,
                    statusCode: entry.statusCode,
                    eTag: entry.eTag
                )
            )
        }
    }
}

/// Per-family `@Observable` slot so registering `"Inter"` invalidates ONLY views referencing `"Inter"`.
@Observable
@MainActor
private final class FontFamilyRevisionSlot {
    var revision: UInt64 = 0
}

/// `@MainActor` observation store backing surgical per-family SwiftUI font invalidation.
@Observable
@MainActor
private final class FontObservationStore {
    var globalRevision: UInt64 = 0
    @ObservationIgnored private var slots: [String: FontFamilyRevisionSlot] = [:]

    func slot(for normalizedFamily: String) -> FontFamilyRevisionSlot {
        if let existing = slots[normalizedFamily] {
            return existing
        }
        let created = FontFamilyRevisionSlot()
        slots[normalizedFamily] = created
        return created
    }

    func bump(families: Set<String>) {
        globalRevision &+= 1
        if families.isEmpty {
            for slot in slots.values {
                slot.revision &+= 1
            }
        } else {
            for family in families {
                slot(for: family).revision &+= 1
            }
        }
    }
}

/// Lazily constructs and owns `@MainActor` observation state without ever blocking
/// off-main-thread initializers on `DispatchQueue.main.sync`.
private final class FontObservationBox: @unchecked Sendable {
    private var store: FontObservationStore?

    @MainActor
    func getOrCreate() -> FontObservationStore {
        if let store {
            return store
        }
        let created = FontObservationStore()
        self.store = created
        return created
    }

    @MainActor
    func bump(families: Set<String>) {
        getOrCreate().bump(families: families)
    }
}

/// Thread-safe CoreText process-scoped custom font registry supporting bundled fonts,
/// remote HTTP/HTTPS font downloads with persistent disk caching, CSS `@font-face`
/// family/weight/style aliasing, and reactive `@Observable` SwiftUI redraws (`font-display: swap`/`block`).
///
/// Uses non-deprecated `CTFontManagerRegisterFontsForURL` and `CTFontManagerCreateFontDescriptorsFromData`
/// across all five Apple platforms (iOS, macOS, tvOS, watchOS, visionOS), deduplicating repeated
/// registrations and reporting failures through ``FyreDiagnostics``.
public final class FyreFontRegistry: Sendable {
    public static let maxFontBytes = 16 * 1024 * 1024

    private struct AliasEntry: Sendable, Equatable {
        let weight: FyreFontWeight
        let style: FyreFontStyle
        let display: FyreFontDisplay
        let postScriptName: String
        let coreTextFamilyName: String
        let sourceURL: URL?
    }

    private struct InFlightLoad: Sendable {
        let id: UUID
        let task: Task<FyreRegisteredFont, any Error>
        var activeWaiters: Int
    }

    private struct ActiveBlockLoad: Sendable {
        var activeCount: Int
        var deadline: ContinuousClock.Instant
        var timeoutTask: Task<Void, Never>?
    }

    private struct State: Sendable {
        var byURL: [URL: FyreRegisteredFont] = [:]
        var byRemoteURL: [URL: FyreRegisteredFont] = [:]
        var byDigest: [String: FyreRegisteredFont] = [:]
        var ownedTempURLs: Set<URL> = []
        var coreTextRegisteredURLs: Set<URL> = []
        var registeredFamilyNames: Set<String> = []
        var registeredPostScriptNames: Set<String> = []
        var aliasesByNormalizedFamily: [String: [AliasEntry]] = [:]
        var loadStatesByNormalizedFamily: [String: FyreFontLoadState] = [:]
        var activeBlockLoads: [String: ActiveBlockLoad] = [:]
        var inFlightByURL: [URL: InFlightLoad] = [:]
    }

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)
    private static let remoteAllowedSchemes: Set<String> = ["http", "https"]

    private let state: Mutex<State>
    private let fetcher: any FyreFontResourceFetcher
    private let cacheConfiguration: FyreFontCacheConfiguration
    private let tempDirectory: URL
    private let diskCacheDirectory: URL
    private let observerBox = FontObservationBox()

    public init(
        fetcher: any FyreFontResourceFetcher = FyreDefaultFontFetcher(),
        cacheConfiguration: FyreFontCacheConfiguration = .default
    ) {
        self.state = Mutex(State())
        self.fetcher = fetcher
        self.cacheConfiguration = cacheConfiguration
        self.tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dev.fyre.crane.fonts", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        if let customCacheDir = cacheConfiguration.cacheDirectory {
            self.diskCacheDirectory = customCacheDir
        } else {
            let cachesBase = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.diskCacheDirectory = cachesBase
                .appendingPathComponent("dev.fyre.crane.fonts", isDirectory: true)
        }
    }

    deinit {
        unregisterAll()
    }

    // MARK: - Reactive Observation (@MainActor)

    /// Global revision bumped whenever any font registers, changes loading state, or unregisters.
    @MainActor
    public var revision: UInt64 {
        observerBox.getOrCreate().globalRevision
    }

    /// Per-family revision read by `FontModifier` / `TextView` so registering a remote font
    /// invalidates ONLY SwiftUI views referencing that CSS family.
    @MainActor
    public func revision(for family: String) -> UInt64 {
        let normalized = Self.normalizeFamily(family)
        guard !normalized.isEmpty else { return 0 }
        return observerBox.getOrCreate().slot(for: normalized).revision
    }

    /// Current loading state for `family`.
    public func loadState(for family: String) -> FyreFontLoadState {
        let normalized = Self.normalizeFamily(family)
        return state.withLock { $0.loadStatesByNormalizedFamily[normalized] ?? .idle }
    }

    // MARK: - Local Registration

    /// Registers a local font file (`.ttf`, `.otf`, `.ttc`) for the current process.
    ///
    /// Repeated calls for the same standardized file URL are idempotent.
    @discardableResult
    public func registerFont(at url: URL) throws -> FyreRegisteredFont {
        guard url.isFileURL else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Cannot register non-file font URL '\(url.absoluteString)'.",
                hint: "Pass a local bundle/cache file URL to registerFont(at:), or call loadFont(_:) for remote http/https fonts."
            )
            throw FyreFontRegistrationError.invalidFileURL(url)
        }

        let canonicalURL = url.standardizedFileURL

        if let existing = state.withLock({ $0.byURL[canonicalURL] }) {
            return existing
        }

        guard FileManager.default.fileExists(atPath: canonicalURL.path) else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Font file does not exist at '\(canonicalURL.path)'.",
                hint: "Verify the font resource is included in the app bundle or downloaded before registration."
            )
            throw FyreFontRegistrationError.invalidFileURL(canonicalURL)
        }

        if let headerData = Self.readHeaderBytes(from: canonicalURL),
           let unsupportedFormat = Self.detectUnsupportedContainerFormat(headerData) {
            reportFailure(
                code: "FYRE-FONT-002",
                message: "Font file '\(canonicalURL.lastPathComponent)' is \(unsupportedFormat), which CoreText cannot register directly.",
                hint: "Serve raw SFNT (.ttf, .otf, .ttc) bytes or decode WOFF/WOFF2 in Crane before registering with CoreText."
            )
            throw FyreFontRegistrationError.unsupportedFormat(unsupportedFormat)
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(canonicalURL as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Font file '\(canonicalURL.lastPathComponent)' did not contain valid font descriptors.",
                hint: "Ensure the font file is an uncorrupted TTF, OTF, or TTC font."
            )
            throw FyreFontRegistrationError.invalidFontData
        }

        let metadata = Self.extractMetadata(from: descriptors, fileURL: canonicalURL)
        let registeredWithCoreText = try registerFileURLWithCoreText(canonicalURL, metadata: metadata)
        recordRegistration(
            metadata,
            digest: nil,
            remoteURL: nil,
            isOwnedTempFile: false,
            registeredWithCoreText: registeredWithCoreText
        )
        notifyFamiliesChanged(Self.normalizedFamilies(from: metadata))
        return metadata
    }

    /// Validates raw font bytes (`.ttf`, `.otf`, `.ttc`) with CoreText and registers them for the current process.
    ///
    /// Identical byte buffers are deduplicated via SHA-256 so repeated `@font-face` deliveries
    /// do not write duplicate files or re-register with CoreText.
    @discardableResult
    public func registerFont(data: Data, fileExtension: String = "ttf") throws -> FyreRegisteredFont {
        try validateFontData(data)

        let digest = Self.sha256Hex(data)
        if let existing = state.withLock({ $0.byDigest[digest] }) {
            return existing
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Rejected invalid font byte payload (\(data.count) bytes) — CoreText found no font descriptors.",
                hint: "Verify the server returned raw SFNT (.ttf/.otf/.ttc) font bytes rather than an HTML error page."
            )
            throw FyreFontRegistrationError.invalidFontData
        }

        let safeExtension = Self.sanitizedExtension(fileExtension, data: data)
        let fileURL: URL
        do {
            try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
            fileURL = tempDirectory
                .appendingPathComponent("\(digest).\(safeExtension)", isDirectory: false)
                .standardizedFileURL
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                try data.write(to: fileURL, options: .atomic)
            }
        } catch {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Failed to stage custom font file: \(error.localizedDescription)",
                hint: "Check available disk space in the app temporary directory."
            )
            throw FyreFontRegistrationError.registrationFailed(error.localizedDescription)
        }

        let metadata = Self.extractMetadata(from: descriptors, fileURL: fileURL)
        let registeredWithCoreText: Bool
        do {
            registeredWithCoreText = try registerFileURLWithCoreText(fileURL, metadata: metadata)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }

        recordRegistration(
            metadata,
            digest: digest,
            remoteURL: nil,
            isOwnedTempFile: true,
            registeredWithCoreText: registeredWithCoreText
        )
        notifyFamiliesChanged(Self.normalizedFamilies(from: metadata))
        return metadata
    }

    // MARK: - CSS @font-face & Remote Web Font Loading

    /// Registers a CSS `@font-face` payload emitted by Crane or a host app.
    ///
    /// - If `payload.data` is supplied (e.g. pre-fetched and WOFF2-decompressed SFNT bytes from Crane),
    ///   registers immediately and binds the CSS family/weight/style alias.
    /// - If `payload.data` is `nil`, downloads `payload.descriptor.sourceURL` via the configured
    ///   ``FyreFontResourceFetcher`` with persistent disk caching and in-flight coalescing.
    @discardableResult
    public func registerFontFace(_ payload: FyreFontFacePayload) async throws -> FyreRegisteredFont {
        if let data = payload.data {
            let ext = payload.fileExtension
                ?? payload.descriptor.sourceURL?.pathExtension
                ?? "ttf"
            let registered = try registerFont(data: data, fileExtension: ext)
            bindAlias(for: payload.descriptor, registered: registered)
            return registered
        }
        return try await loadFont(payload.descriptor, fileExtension: payload.fileExtension)
    }

    /// Loads a remote (or local `file://`) font described by `descriptor`, caches downloaded SFNT bytes
    /// on disk under `Library/Caches`, registers them with CoreText, binds the CSS family alias, and
    /// reactively notifies SwiftUI views referencing `descriptor.family`.
    @discardableResult
    public func loadFont(
        _ descriptor: FyreFontFaceDescriptor,
        fileExtension: String? = nil
    ) async throws -> FyreRegisteredFont {
        guard let url = descriptor.sourceURL else {
            throw FyreFontRegistrationError.missingSourceURL
        }

        // Local file:// URLs register directly without network I/O.
        if url.isFileURL {
            let registered = try registerFont(at: url)
            bindAlias(for: descriptor, registered: registered)
            return registered
        }

        let scheme = url.scheme?.lowercased() ?? ""
        guard Self.remoteAllowedSchemes.contains(scheme) else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Rejected remote font URL '\(url.absoluteString)' with unsupported scheme '\(scheme)'.",
                hint: "Use an http:// or https:// URL for remote fonts."
            )
            throw FyreFontRegistrationError.unsupportedScheme(scheme)
        }

        let normalizedFamily = Self.normalizeFamily(descriptor.family)

        // 1. Fast path: already registered in memory for this remote URL.
        if let existing = state.withLock({ $0.byRemoteURL[url] }) {
            bindAlias(for: descriptor, registered: existing)
            return existing
        }

        // 2. Fast path: persistent disk cache hit (<1 ms, zero network I/O).
        if let cachedFileURL = findCachedDiskFile(for: url) {
            do {
                let registered = try registerDiskCachedFont(at: cachedFileURL, remoteURL: url)
                bindAlias(for: descriptor, registered: registered)
                return registered
            } catch {
                // Corrupt or unreadable cached file — evict and re-download cleanly.
                try? FileManager.default.removeItem(at: cachedFileURL)
            }
        }

        // 3. Network download with in-flight URL coalescing and font-display tracking.
        let startedBlockDisplay = beginLoadingState(for: normalizedFamily, display: descriptor.display)
        if startedBlockDisplay {
            notifyFamiliesChanged([normalizedFamily])
        }

        let (entryID, task) = acquireOrCreateInFlightLoad(url: url, preferredExtension: fileExtension)
        do {
            let registered = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                self.releaseInFlightWaiter(for: url, entryID: entryID)
            }
            endLoadingState(for: normalizedFamily, display: descriptor.display, outcome: .loaded)
            bindAlias(for: descriptor, registered: registered)
            return registered
        } catch {
            releaseInFlightWaiter(for: url, entryID: entryID)
            let failedState: FyreFontLoadState = (error is CancellationError)
                ? .idle
                : .failed(error.localizedDescription)
            endLoadingState(for: normalizedFamily, display: descriptor.display, outcome: failedState)
            notifyFamiliesChanged([normalizedFamily])
            throw error
        }
    }

    /// Manually associates a CSS `font-family` alias + weight/style with an already-registered font.
    public func bindAlias(
        for descriptor: FyreFontFaceDescriptor,
        registered: FyreRegisteredFont
    ) {
        let normalizedFamily = Self.normalizeFamily(descriptor.family)
        guard !normalizedFamily.isEmpty,
              let postScriptName = Self.selectBestPostScriptName(
                from: registered,
                weight: descriptor.weight,
                style: descriptor.style
              ) else {
            return
        }

        let coreTextFamily = registered.familyNames.first ?? postScriptName
        let entry = AliasEntry(
            weight: descriptor.weight,
            style: descriptor.style,
            display: descriptor.display,
            postScriptName: postScriptName,
            coreTextFamilyName: coreTextFamily,
            sourceURL: descriptor.sourceURL
        )

        state.withLock { state in
            var entries = state.aliasesByNormalizedFamily[normalizedFamily] ?? []
            entries.removeAll { $0.weight == entry.weight && $0.style == entry.style }
            entries.append(entry)
            state.aliasesByNormalizedFamily[normalizedFamily] = entries
            state.loadStatesByNormalizedFamily[normalizedFamily] = .loaded
            state.registeredFamilyNames.insert(descriptor.family)
        }

        var affected = Self.normalizedFamilies(from: registered)
        affected.insert(normalizedFamily)
        notifyFamiliesChanged(affected)
    }

    /// Resolves a CSS/VML custom font family + weight/italic request to the best registered
    /// CoreText PostScript name following CSS Fonts Level 4 weight & style matching.
    public func resolveCustomFont(
        family: String,
        weight: FyreFontWeight = .regular,
        isItalic: Bool = false
    ) -> FyreResolvedCustomFont {
        let normalized = Self.normalizeFamily(family)
        guard !normalized.isEmpty else {
            return FyreResolvedCustomFont(
                coreTextName: family,
                matchedAlias: false,
                matchedWeight: false,
                matchedItalic: false,
                shouldHideForBlockDisplay: false
            )
        }

        return state.withLock { state in
            if let aliases = state.aliasesByNormalizedFamily[normalized], !aliases.isEmpty {
                let best = Self.matchCSSAlias(in: aliases, targetWeight: weight, targetItalic: isItalic)
                return FyreResolvedCustomFont(
                    coreTextName: best.postScriptName,
                    matchedAlias: true,
                    matchedWeight: best.weight == weight,
                    matchedItalic: best.style.isSlanted == isItalic,
                    shouldHideForBlockDisplay: false
                )
            }

            let shouldHide: Bool
            if let activeBlock = state.activeBlockLoads[normalized],
               activeBlock.activeCount > 0,
               ContinuousClock.now < activeBlock.deadline {
                shouldHide = true
            } else {
                shouldHide = false
            }

            return FyreResolvedCustomFont(
                coreTextName: family,
                matchedAlias: false,
                matchedWeight: false,
                matchedItalic: false,
                shouldHideForBlockDisplay: shouldHide
            )
        }
    }

    /// Returns all font family names (including registered CSS aliases) tracked by this registry.
    public var registeredFamilyNames: Set<String> {
        state.withLock { $0.registeredFamilyNames }
    }

    /// Returns all PostScript font names registered through this registry.
    public var registeredPostScriptNames: Set<String> {
        state.withLock { $0.registeredPostScriptNames }
    }

    /// Number of distinct font files currently registered through this registry.
    public var registeredFontCount: Int {
        state.withLock { $0.byURL.count }
    }

    /// Returns whether a font with `familyName` (exact or CSS alias, case-insensitive) is registered.
    public func isRegistered(familyName: String) -> Bool {
        let normalized = Self.normalizeFamily(familyName)
        return state.withLock { state in
            state.registeredFamilyNames.contains(familyName)
                || (state.aliasesByNormalizedFamily[normalized]?.isEmpty == false)
        }
    }

    /// Cancels any active remote font downloads and clears all cached font files from the disk cache directory.
    public func clearDiskCache() {
        let tasksToCancel: [Task<FyreRegisteredFont, any Error>] = state.withLock { state in
            let tasks = state.inFlightByURL.values.map(\.task)
            state.inFlightByURL.removeAll()
            state.byRemoteURL.removeAll()
            return tasks
        }
        for task in tasksToCancel {
            task.cancel()
        }
        if FileManager.default.fileExists(atPath: diskCacheDirectory.path) {
            try? FileManager.default.removeItem(at: diskCacheDirectory)
        }
    }

    /// Unregisters all process-scoped fonts registered through this instance, cancels in-flight downloads,
    /// and cleans up staged temporary files.
    public func unregisterAll() {
        let (urlsToUnregister, ownedFiles, inFlightTasks, blockTasks): (
            [URL],
            Set<URL>,
            [Task<FyreRegisteredFont, any Error>],
            [Task<Void, Never>]
        ) = state.withLock { state in
            let urls = Array(state.coreTextRegisteredURLs)
            let tempFiles = state.ownedTempURLs
            let downloads = state.inFlightByURL.values.map(\.task)
            let timers = state.activeBlockLoads.values.compactMap(\.timeoutTask)
            state.byURL.removeAll(keepingCapacity: false)
            state.byRemoteURL.removeAll(keepingCapacity: false)
            state.byDigest.removeAll(keepingCapacity: false)
            state.ownedTempURLs.removeAll(keepingCapacity: false)
            state.coreTextRegisteredURLs.removeAll(keepingCapacity: false)
            state.registeredFamilyNames.removeAll(keepingCapacity: false)
            state.registeredPostScriptNames.removeAll(keepingCapacity: false)
            state.aliasesByNormalizedFamily.removeAll(keepingCapacity: false)
            state.loadStatesByNormalizedFamily.removeAll(keepingCapacity: false)
            state.activeBlockLoads.removeAll(keepingCapacity: false)
            state.inFlightByURL.removeAll(keepingCapacity: false)
            return (urls, tempFiles, downloads, timers)
        }

        for task in inFlightTasks {
            task.cancel()
        }
        for timer in blockTasks {
            timer.cancel()
        }
        for url in urlsToUnregister {
            _ = CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil)
        }
        for tempURL in ownedFiles {
            try? FileManager.default.removeItem(at: tempURL)
        }
        if !ownedFiles.isEmpty {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        notifyFamiliesChanged([])
    }

    // MARK: - In-Flight Coalescing & Disk Cache Helpers

    private func acquireOrCreateInFlightLoad(
        url: URL,
        preferredExtension: String?
    ) -> (UUID, Task<FyreRegisteredFont, any Error>) {
        state.withLock { state in
            if var existing = state.inFlightByURL[url] {
                existing.activeWaiters += 1
                state.inFlightByURL[url] = existing
                return (existing.id, existing.task)
            }

            let entryID = UUID()
            let fetcher = self.fetcher
            let maxBytes = self.cacheConfiguration.maxDownloadBytes

            let task = Task.detached(priority: .userInitiated) { [weak self] () throws -> FyreRegisteredFont in
                guard let self else { throw CancellationError() }
                do {
                    let response = try await fetcher.fetchFontData(from: url, maxBytes: maxBytes)
                    try Task.checkCancellation()
                    try self.validateFontData(response.data)

                    guard let descriptors = CTFontManagerCreateFontDescriptorsFromData(response.data as CFData) as? [CTFontDescriptor],
                          !descriptors.isEmpty else {
                        self.reportFailure(
                            code: "FYRE-FONT-001",
                            message: "Remote font '\(url.lastPathComponent)' did not contain valid CoreText font descriptors.",
                            hint: "Verify the URL returns raw .ttf, .otf, or .ttc font bytes."
                        )
                        throw FyreFontRegistrationError.invalidFontData
                    }

                    let inferredExt = preferredExtension
                        ?? Self.extensionFromMimeType(response.mimeType)
                        ?? (url.pathExtension.isEmpty ? nil : url.pathExtension)
                        ?? "ttf"
                    let safeExt = Self.sanitizedExtension(inferredExt, data: response.data)
                    let registered = try self.persistAndRegisterRemoteFont(
                        data: response.data,
                        descriptors: descriptors,
                        remoteURL: url,
                        fileExtension: safeExt
                    )
                    self.completeInFlightLoad(url: url, entryID: entryID)
                    return registered
                } catch {
                    self.completeInFlightLoad(url: url, entryID: entryID)
                    throw error
                }
            }

            state.inFlightByURL[url] = InFlightLoad(id: entryID, task: task, activeWaiters: 1)
            return (entryID, task)
        }
    }

    private func releaseInFlightWaiter(for url: URL, entryID: UUID) {
        let taskToCancel: Task<FyreRegisteredFont, any Error>? = state.withLock { state in
            guard var entry = state.inFlightByURL[url], entry.id == entryID else {
                return nil
            }
            entry.activeWaiters -= 1
            if entry.activeWaiters <= 0 {
                state.inFlightByURL.removeValue(forKey: url)
                return entry.task
            }
            state.inFlightByURL[url] = entry
            return nil
        }
        taskToCancel?.cancel()
    }

    private func completeInFlightLoad(url: URL, entryID: UUID) {
        state.withLock { state in
            if state.inFlightByURL[url]?.id == entryID {
                state.inFlightByURL.removeValue(forKey: url)
            }
        }
    }

    private func persistAndRegisterRemoteFont(
        data: Data,
        descriptors: [CTFontDescriptor],
        remoteURL: URL,
        fileExtension: String
    ) throws -> FyreRegisteredFont {
        let digest = Self.sha256Hex(data)
        if let existing = state.withLock({ $0.byDigest[digest] }) {
            state.withLock { $0.byRemoteURL[remoteURL] = existing }
            return existing
        }

        let useDiskCache = cacheConfiguration.maxDiskBytes > 0 && cacheConfiguration.maxDiskEntries > 0
        let targetDir = useDiskCache ? diskCacheDirectory : tempDirectory
        let fileName = useDiskCache
            ? "url-\(Self.sha256Hex(Data(remoteURL.absoluteString.utf8))).\(fileExtension)"
            : "\(digest).\(fileExtension)"

        let fileURL: URL
        do {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            fileURL = targetDir.appendingPathComponent(fileName, isDirectory: false).standardizedFileURL
            try data.write(to: fileURL, options: .atomic)
        } catch {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Failed to persist downloaded font '\(remoteURL.lastPathComponent)': \(error.localizedDescription)",
                hint: "Check available disk space in the app cache directory."
            )
            throw FyreFontRegistrationError.registrationFailed(error.localizedDescription)
        }

        let metadata = Self.extractMetadata(from: descriptors, fileURL: fileURL)
        let registeredWithCoreText: Bool
        do {
            registeredWithCoreText = try registerFileURLWithCoreText(fileURL, metadata: metadata)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }

        if useDiskCache {
            trimDiskCacheIfNeeded(preserving: fileURL)
        }

        recordRegistration(
            metadata,
            digest: digest,
            remoteURL: remoteURL,
            isOwnedTempFile: !useDiskCache,
            registeredWithCoreText: registeredWithCoreText
        )
        notifyFamiliesChanged(Self.normalizedFamilies(from: metadata))
        return metadata
    }

    private func registerDiskCachedFont(at cachedFileURL: URL, remoteURL: URL) throws -> FyreRegisteredFont {
        let canonicalURL = cachedFileURL.standardizedFileURL
        if let existing = state.withLock({ $0.byURL[canonicalURL] }) {
            state.withLock { $0.byRemoteURL[remoteURL] = existing }
            return existing
        }

        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(canonicalURL as CFURL) as? [CTFontDescriptor],
              !descriptors.isEmpty else {
            throw FyreFontRegistrationError.invalidFontData
        }

        let metadata = Self.extractMetadata(from: descriptors, fileURL: canonicalURL)
        let registeredWithCoreText = try registerFileURLWithCoreText(canonicalURL, metadata: metadata)
        // Touch modification date so LRU keeps frequently used cached fonts warm.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: canonicalURL.path)

        recordRegistration(
            metadata,
            digest: nil,
            remoteURL: remoteURL,
            isOwnedTempFile: false,
            registeredWithCoreText: registeredWithCoreText
        )
        notifyFamiliesChanged(Self.normalizedFamilies(from: metadata))
        return metadata
    }

    private func findCachedDiskFile(for remoteURL: URL) -> URL? {
        guard cacheConfiguration.maxDiskBytes > 0 && cacheConfiguration.maxDiskEntries > 0 else {
            return nil
        }
        let hash = Self.sha256Hex(Data(remoteURL.absoluteString.utf8))
        let prefix = "url-\(hash)."
        for ext in ["ttf", "otf", "ttc"] {
            let candidate = diskCacheDirectory
                .appendingPathComponent("\(prefix)\(ext)", isDirectory: false)
                .standardizedFileURL
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private func trimDiskCacheIfNeeded(preserving protectedURL: URL) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: diskCacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var entries: [(url: URL, size: Int, modified: Date)] = []
        var totalSize = 0
        for fileURL in urls {
            let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? 0
            let modified = values?.contentModificationDate ?? .distantPast
            entries.append((fileURL.standardizedFileURL, size, modified))
            totalSize += size
        }

        guard entries.count > cacheConfiguration.maxDiskEntries
            || totalSize > cacheConfiguration.maxDiskBytes else {
            return
        }

        entries.sort { $0.modified < $1.modified }
        var remainingCount = entries.count
        for entry in entries {
            if remainingCount <= cacheConfiguration.maxDiskEntries
                && totalSize <= cacheConfiguration.maxDiskBytes {
                break
            }
            if entry.url == protectedURL.standardizedFileURL {
                continue
            }
            // Don't delete files currently registered in this active process.
            let isInUse = state.withLock { $0.byURL[entry.url] != nil }
            if isInUse {
                continue
            }
            try? FileManager.default.removeItem(at: entry.url)
            totalSize = max(0, totalSize - entry.size)
            remainingCount -= 1
        }
    }

    // MARK: - Block Display Lifecycle

    private func beginLoadingState(for normalizedFamily: String, display: FyreFontDisplay) -> Bool {
        guard !normalizedFamily.isEmpty else { return false }
        let blockTimeout = cacheConfiguration.blockDisplayTimeout
        return state.withLock { state in
            if state.aliasesByNormalizedFamily[normalizedFamily]?.isEmpty == false {
                return false
            }
            state.loadStatesByNormalizedFamily[normalizedFamily] = .loading(display: display)
            guard display == .block, blockTimeout > .zero else {
                return false
            }

            let deadline = ContinuousClock.now.advanced(by: blockTimeout)
            if var existing = state.activeBlockLoads[normalizedFamily] {
                existing.activeCount += 1
                existing.deadline = max(existing.deadline, deadline)
                state.activeBlockLoads[normalizedFamily] = existing
                return false
            }

            let timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: blockTimeout)
                guard !Task.isCancelled, let self else { return }
                self.notifyFamiliesChanged([normalizedFamily])
            }
            state.activeBlockLoads[normalizedFamily] = ActiveBlockLoad(
                activeCount: 1,
                deadline: deadline,
                timeoutTask: timeoutTask
            )
            return true
        }
    }

    private func endLoadingState(
        for normalizedFamily: String,
        display: FyreFontDisplay,
        outcome: FyreFontLoadState
    ) {
        guard !normalizedFamily.isEmpty else { return }
        let taskToCancel: Task<Void, Never>? = state.withLock { state in
            if state.aliasesByNormalizedFamily[normalizedFamily]?.isEmpty != false {
                state.loadStatesByNormalizedFamily[normalizedFamily] = outcome
            }
            guard display == .block, var active = state.activeBlockLoads[normalizedFamily] else {
                return nil
            }
            active.activeCount -= 1
            if active.activeCount <= 0 {
                state.activeBlockLoads.removeValue(forKey: normalizedFamily)
                return active.timeoutTask
            }
            state.activeBlockLoads[normalizedFamily] = active
            return nil
        }
        taskToCancel?.cancel()
    }

    // MARK: - Validation, CoreText Registration & CSS Matching

    private func validateFontData(_ data: Data) throws {
        guard !data.isEmpty else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Ignored empty font data payload.",
                hint: "Ensure the font resource completed downloading before registering it."
            )
            throw FyreFontRegistrationError.emptyData
        }
        guard data.count <= cacheConfiguration.maxDownloadBytes else {
            reportFailure(
                code: "FYRE-FONT-001",
                message: "Rejected font payload of \(data.count) bytes (limit: \(cacheConfiguration.maxDownloadBytes) bytes).",
                hint: "Subset large custom web fonts before serving."
            )
            throw FyreFontRegistrationError.dataTooLarge(limitBytes: cacheConfiguration.maxDownloadBytes)
        }
        if let unsupportedFormat = Self.detectUnsupportedContainerFormat(data) {
            reportFailure(
                code: "FYRE-FONT-002",
                message: "Rejected \(unsupportedFormat) font payload — CoreText cannot register \(unsupportedFormat) directly.",
                hint: "Serve raw SFNT (.ttf, .otf, .ttc) bytes or let Crane decompress WOFF/WOFF2 before passing bytes to FyreFontRegistry."
            )
            throw FyreFontRegistrationError.unsupportedFormat(unsupportedFormat)
        }
    }

    private static func detectUnsupportedContainerFormat(_ data: Data) -> String? {
        guard data.count >= 4 else { return nil }
        let b0 = data[data.startIndex]
        let b1 = data[data.index(data.startIndex, offsetBy: 1)]
        let b2 = data[data.index(data.startIndex, offsetBy: 2)]
        let b3 = data[data.index(data.startIndex, offsetBy: 3)]
        // 'wOFF' = 0x77 0x4F 0x46 0x46
        if b0 == 0x77, b1 == 0x4F, b2 == 0x46, b3 == 0x46 {
            return "WOFF"
        }
        // 'wOF2' = 0x77 0x4F 0x46 0x32
        if b0 == 0x77, b1 == 0x4F, b2 == 0x46, b3 == 0x32 {
            return "WOFF2"
        }
        return nil
    }

    private static func readHeaderBytes(from fileURL: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: 4)
    }

    /// Registers `fileURL` with CoreText for the current process.
    ///
    /// Returns `true` when CoreText registered `fileURL` directly, or `false` when every face
    /// in `metadata` was already registered in the system/process catalog (for example on iOS/tvOS/
    /// watchOS/visionOS where `libGSFont.dylib` rejects duplicate copies of installed system fonts).
    private func registerFileURLWithCoreText(
        _ fileURL: URL,
        metadata: FyreRegisteredFont
    ) throws -> Bool {
        var cfError: Unmanaged<CFError>?
        let succeeded = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &cfError)
        if succeeded {
            FyreLoggers.media.debug("Registered custom font at \(fileURL.lastPathComponent, privacy: .public)")
            return true
        }

        if let error = cfError?.takeRetainedValue() {
            let domain = CFErrorGetDomain(error) as String?
            let code = CFErrorGetCode(error)
            if domain == (kCTFontManagerErrorDomain as String),
               code == CTFontManagerError.alreadyRegistered.rawValue
                || code == CTFontManagerError.duplicatedName.rawValue {
                return false
            }
            // On iOS/tvOS/watchOS/visionOS, libGSFont.dylib reports generic registrationFailed
            // ("Font registration was unsuccessful.") when the font's PostScript names already
            // exist in the system or process catalog. Verify all extracted faces resolve before
            // treating the duplicate as an idempotent success.
            if Self.allPostScriptNamesResolvableInCoreText(metadata.postScriptNames) {
                FyreLoggers.media.debug(
                    "Font '\(fileURL.lastPathComponent, privacy: .public)' already available in CoreText (\(metadata.postScriptNames.joined(separator: ", "), privacy: .public))."
                )
                return false
            }
            let description = (CFErrorCopyDescription(error) as String?) ?? "CoreText error \(code)"
            reportFailure(
                code: "FYRE-FONT-001",
                message: "CoreText failed to register '\(fileURL.lastPathComponent)': \(description)",
                hint: "Confirm the font format is supported by CoreText on this Apple platform (.ttf, .otf, .ttc)."
            )
            throw FyreFontRegistrationError.registrationFailed(description)
        }

        if Self.allPostScriptNamesResolvableInCoreText(metadata.postScriptNames) {
            return false
        }

        reportFailure(
            code: "FYRE-FONT-001",
            message: "CoreText failed to register '\(fileURL.lastPathComponent)'.",
            hint: "Confirm the font file is readable and valid."
        )
        throw FyreFontRegistrationError.registrationFailed("Unknown CoreText registration error")
    }

    private static func allPostScriptNamesResolvableInCoreText(_ postScriptNames: [String]) -> Bool {
        guard !postScriptNames.isEmpty else { return false }
        for name in postScriptNames {
            let descriptor = CTFontDescriptorCreateWithNameAndSize(name as CFString, 0)
            guard CTFontDescriptorCreateMatchingFontDescriptor(descriptor, nil) != nil else {
                return false
            }
        }
        return true
    }

    private func recordRegistration(
        _ font: FyreRegisteredFont,
        digest: String?,
        remoteURL: URL?,
        isOwnedTempFile: Bool,
        registeredWithCoreText: Bool
    ) {
        state.withLock { state in
            state.byURL[font.fileURL] = font
            if let digest {
                state.byDigest[digest] = font
            }
            if let remoteURL {
                state.byRemoteURL[remoteURL] = font
            }
            if isOwnedTempFile {
                state.ownedTempURLs.insert(font.fileURL)
            }
            if registeredWithCoreText {
                state.coreTextRegisteredURLs.insert(font.fileURL)
            }
            state.registeredFamilyNames.formUnion(font.familyNames)
            state.registeredPostScriptNames.formUnion(font.postScriptNames)
        }
    }

    private func notifyFamiliesChanged(_ families: Set<String>) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.observerBox.bump(families: families)
            }
        } else {
            let box = self.observerBox
            Task { @MainActor in
                box.bump(families: families)
            }
        }
    }

    private func reportFailure(code: String, message: String, hint: String) {
        FyreLoggers.media.warning("[\(code, privacy: .public)] \(message, privacy: .public)")
        Task { @MainActor in
            FyreDiagnostics.emit(
                severity: .warning,
                category: .media,
                code: code,
                message: message,
                hint: hint
            )
        }
    }

    /// Selects the closest PostScript name when a `.ttc` collection contains multiple faces.
    private static func selectBestPostScriptName(
        from registered: FyreRegisteredFont,
        weight: FyreFontWeight,
        style: FyreFontStyle
    ) -> String? {
        guard !registered.postScriptNames.isEmpty else {
            return registered.familyNames.first
        }
        if registered.postScriptNames.count == 1 {
            return registered.postScriptNames[0]
        }

        let wantItalic = style.isSlanted
        let wantBold = weight >= .semibold
        var best = registered.postScriptNames[0]
        var bestScore = Int.min

        for name in registered.postScriptNames {
            let lower = name.lowercased()
            let isItalic = lower.contains("italic") || lower.contains("oblique")
            let isBold = lower.contains("bold") || lower.contains("black") || lower.contains("heavy") || lower.contains("semibold")
            var score = 0
            if isItalic == wantItalic { score += 4 }
            if isBold == wantBold { score += 2 }
            if !wantItalic && !wantBold && (lower.contains("regular") || (!isItalic && !isBold)) {
                score += 1
            }
            if score > bestScore {
                bestScore = score
                best = name
            }
        }
        return best
    }

    /// CSS Fonts Level 4 font-matching algorithm across registered aliases for a family.
    private static func matchCSSAlias(
        in aliases: [AliasEntry],
        targetWeight: FyreFontWeight,
        targetItalic: Bool
    ) -> AliasEntry {
        // 1. Style preference: exact slant match first, otherwise fall back to all aliases.
        let styleMatches = aliases.filter { $0.style.isSlanted == targetItalic }
        let pool = styleMatches.isEmpty ? aliases : styleMatches

        // 2. Exact weight match.
        if let exact = pool.first(where: { $0.weight == targetWeight }) {
            return exact
        }

        let target = targetWeight.rawValue

        // 3. CSS Fonts Level 4 weight fallback rules:
        //    - 400..500: search ascending up to 500, then descending < target, then ascending > 500
        //    - < 400: search descending first, then ascending
        //    - > 500: search ascending first, then descending
        if target >= 400 && target <= 500 {
            if let mid = pool.filter({ $0.weight.rawValue > target && $0.weight.rawValue <= 500 })
                .min(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return mid
            }
            if let lighter = pool.filter({ $0.weight.rawValue < target })
                .max(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return lighter
            }
            if let heavier = pool.filter({ $0.weight.rawValue > 500 })
                .min(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return heavier
            }
        } else if target < 400 {
            if let lighter = pool.filter({ $0.weight.rawValue < target })
                .max(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return lighter
            }
            if let heavier = pool.filter({ $0.weight.rawValue > target })
                .min(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return heavier
            }
        } else {
            if let heavier = pool.filter({ $0.weight.rawValue > target })
                .min(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return heavier
            }
            if let lighter = pool.filter({ $0.weight.rawValue < target })
                .max(by: { $0.weight.rawValue < $1.weight.rawValue }) {
                return lighter
            }
        }

        return pool[0]
    }

    private static func extractMetadata(
        from descriptors: [CTFontDescriptor],
        fileURL: URL
    ) -> FyreRegisteredFont {
        var families: [String] = []
        var seenFamilies: Set<String> = []
        var postScripts: [String] = []
        var seenPostScripts: Set<String> = []

        for descriptor in descriptors {
            if let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String,
               !family.isEmpty,
               seenFamilies.insert(family).inserted {
                families.append(family)
            }
            if let psName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
               !psName.isEmpty,
               seenPostScripts.insert(psName).inserted {
                postScripts.append(psName)
            }
        }

        return FyreRegisteredFont(
            familyNames: families,
            postScriptNames: postScripts,
            fileURL: fileURL
        )
    }

    private static func normalizeFamily(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func normalizedFamilies(from registered: FyreRegisteredFont) -> Set<String> {
        var result: Set<String> = []
        for name in registered.familyNames {
            let normalized = normalizeFamily(name)
            if !normalized.isEmpty { result.insert(normalized) }
        }
        for name in registered.postScriptNames {
            let normalized = normalizeFamily(name)
            if !normalized.isEmpty { result.insert(normalized) }
        }
        return result
    }

    private static func extensionFromMimeType(_ mimeType: String?) -> String? {
        guard let lower = mimeType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        switch lower {
        case "font/ttf", "font/sfnt", "application/x-font-ttf", "application/x-font-truetype":
            return "ttf"
        case "font/otf", "application/x-font-opentype", "application/vnd.ms-opentype":
            return "otf"
        case "font/collection":
            return "ttc"
        default:
            return nil
        }
    }

    private static func sanitizedExtension(_ raw: String, data: Data) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "ttf", "otf", "ttc":
            return lower
        default:
            // Inspect SFNT signature: 'OTTO' -> otf, 'ttcf' -> ttc, otherwise ttf.
            if data.count >= 4 {
                let b0 = data[data.startIndex]
                let b1 = data[data.index(data.startIndex, offsetBy: 1)]
                let b2 = data[data.index(data.startIndex, offsetBy: 2)]
                let b3 = data[data.index(data.startIndex, offsetBy: 3)]
                if b0 == 0x4F, b1 == 0x54, b2 == 0x54, b3 == 0x4F { return "otf" } // OTTO
                if b0 == 0x74, b1 == 0x74, b2 == 0x63, b3 == 0x66 { return "ttc" } // ttcf
            }
            return "ttf"
        }
    }

    private static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0f)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

import CoreGraphics
import Foundation
import ImageIO
import os
import SwiftUI
import Synchronization
import FyreBridge

/// Errors raised while fetching or decoding remote images through ``FyreImageLoader``.
public enum FyreImageLoadError: Error, LocalizedError, Sendable, Equatable {
    case unsupportedScheme(String)
    case invalidHTTPStatus(Int)
    case responseTooLarge(limitBytes: Int)
    case emptyResponse
    case decodeFailed
    case transportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedScheme(let scheme):
            return "Unsupported image URL scheme '\(scheme)'."
        case .invalidHTTPStatus(let status):
            return "Image request failed with HTTP status \(status)."
        case .responseTooLarge(let limitBytes):
            return "Image response exceeded the maximum allowed size (\(limitBytes) bytes)."
        case .emptyResponse:
            return "Image response was empty."
        case .decodeFailed:
            return "Unable to decode image data."
        case .transportFailed(let message):
            return message
        }
    }
}

/// Decoded, thread-safe CoreGraphics image ready for zero-copy SwiftUI presentation.
public struct FyreDecodedImage: @unchecked Sendable {
    public let cgImage: CGImage
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let byteCost: Int

    public init(cgImage: CGImage) {
        self.cgImage = cgImage
        self.pixelWidth = cgImage.width
        self.pixelHeight = cgImage.height
        let computed = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
        self.byteCost = computed.overflow ? Int.max : max(0, computed.partialValue)
    }

    /// Converts the decoded bitmap into a `SwiftUI.Image` at the requested display scale.
    public func swiftUIImage(scale: CGFloat) -> SwiftUI.Image {
        let safeScale = (scale.isFinite && scale > 0) ? scale : 1.0
        return SwiftUI.Image(decorative: cgImage, scale: safeScale, orientation: .up)
    }
}

/// Cache and decoding safety limits for ``FyreImageLoader``.
public struct FyreImageLoaderConfiguration: Sendable, Equatable {
    public var maxEntries: Int
    public var maxMemoryBytes: Int
    public var maxDownloadBytes: Int
    public var maxPixelDimension: Int

    public static var `default`: FyreImageLoaderConfiguration {
        #if os(watchOS)
        return FyreImageLoaderConfiguration(
            maxEntries: 16,
            maxMemoryBytes: 16 * 1024 * 1024,
            maxDownloadBytes: 8 * 1024 * 1024,
            maxPixelDimension: 1024
        )
        #else
        return FyreImageLoaderConfiguration(
            maxEntries: 64,
            maxMemoryBytes: 64 * 1024 * 1024,
            maxDownloadBytes: 20 * 1024 * 1024,
            maxPixelDimension: 4096
        )
        #endif
    }

    public init(
        maxEntries: Int,
        maxMemoryBytes: Int,
        maxDownloadBytes: Int,
        maxPixelDimension: Int
    ) {
        self.maxEntries = max(0, maxEntries)
        self.maxMemoryBytes = max(0, maxMemoryBytes)
        self.maxDownloadBytes = max(1, maxDownloadBytes)
        self.maxPixelDimension = max(1, maxPixelDimension)
    }
}

/// Default `URLSession`-backed ``FyreImageResourceFetcher`` enforcing `http`/`https` allowlisting,
/// HTTP 2xx status validation, streaming byte caps, and prompt task cancellation.
public final class FyreDefaultImageFetcher: FyreImageResourceFetcher, Sendable {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    private static let sharedClient: StreamingClient = {
        let config = URLSessionConfiguration.ephemeral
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

    public func fetchImageData(from url: URL, maxBytes: Int) async throws -> FyreImageFetchResponse {
        let scheme = url.scheme?.lowercased() ?? ""
        guard Self.allowedSchemes.contains(scheme) else {
            throw FyreImageLoadError.unsupportedScheme(scheme)
        }
        guard maxBytes > 0 else {
            throw FyreImageLoadError.responseTooLarge(limitBytes: 0)
        }
        return try await client.fetch(url: url, maxBytes: maxBytes)
    }

    /// Streaming `URLSessionDataDelegate` that enforces `maxBytes` incrementally per received chunk
    /// without per-byte async overhead or unbounded memory growth.
    private final class StreamingClient: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private struct ActiveTransfer {
            let maxBytes: Int
            var statusCode: Int?
            var mimeType: String?
            var data: Data = Data()
            var failure: (any Error)?
            var continuation: CheckedContinuation<FyreImageFetchResponse, any Error>?
        }

        private let lock = Mutex<[Int: ActiveTransfer]>([:])
        private let ownsSession: Bool
        private var session: URLSession!

        init(configuration: URLSessionConfiguration, ownsSession: Bool) {
            self.ownsSession = ownsSession
            super.init()
            let queue = OperationQueue()
            queue.name = "dev.fyre.crane.image-fetcher"
            queue.maxConcurrentOperationCount = 4
            self.session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        }

        deinit {
            if ownsSession {
                session?.invalidateAndCancel()
            }
        }

        func fetch(url: URL, maxBytes: Int) async throws -> FyreImageFetchResponse {
            try Task.checkCancellation()

            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.cachePolicy = .useProtocolCachePolicy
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
                let pending: CheckedContinuation<FyreImageFetchResponse, any Error>? = lock.withLock { transfers in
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
                    if !(200..<300).contains(http.statusCode) {
                        entry.failure = FyreImageLoadError.invalidHTTPStatus(http.statusCode)
                        transfers[taskID] = entry
                        disposition = .cancel
                        return
                    }
                }
                if response.expectedContentLength > 0,
                   response.expectedContentLength > Int64(entry.maxBytes) {
                    entry.failure = FyreImageLoadError.responseTooLarge(limitBytes: entry.maxBytes)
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
                    entry.failure = FyreImageLoadError.responseTooLarge(limitBytes: entry.maxBytes)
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
            let finished: ActiveTransfer? = lock.withLock { transfers in
                transfers.removeValue(forKey: taskID)
            }
            guard let transfer = finished, let continuation = transfer.continuation else {
                return
            }

            if let explicitFailure = transfer.failure {
                continuation.resume(throwing: explicitFailure)
                return
            }
            if let error {
                if let urlError = error as? URLError, urlError.code == .cancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    continuation.resume(throwing: FyreImageLoadError.transportFailed(error.localizedDescription))
                }
                return
            }
            guard !transfer.data.isEmpty else {
                continuation.resume(throwing: FyreImageLoadError.emptyResponse)
                return
            }
            continuation.resume(
                returning: FyreImageFetchResponse(
                    data: transfer.data,
                    mimeType: transfer.mimeType,
                    statusCode: transfer.statusCode
                )
            )
        }
    }
}

/// Bounded, off-main-actor image loader with request coalescing, `ImageIO` decoding,
/// pixel-dimension capping, and deterministic LRU + memory-budget eviction.
///
/// Synchronous cache reads (`cachedImage(for:)`) allow `<AsyncImage>` views to render cached
/// bitmaps on the very first frame without flicker, while misses coalesce concurrent callers
/// onto a single off-main-actor fetch + `CGImageSource` decode.
public final class FyreImageLoader: Sendable {
    private struct CacheEntry: Sendable {
        let image: FyreDecodedImage
        var lastAccessTick: UInt64
    }

    private struct InFlightEntry: Sendable {
        let id: UUID
        let task: Task<FyreDecodedImage, any Error>
        var activeWaiters: Int
    }

    private struct State: Sendable {
        var entries: [URL: CacheEntry] = [:]
        var totalBytes: Int = 0
        var accessTick: UInt64 = 0
        var inFlight: [URL: InFlightEntry] = [:]

        mutating func nextTick() -> UInt64 {
            accessTick &+= 1
            return accessTick
        }
    }

    public let configuration: FyreImageLoaderConfiguration

    private let fetcher: any FyreImageResourceFetcher
    private let state: Mutex<State>

    public init(
        fetcher: any FyreImageResourceFetcher = FyreDefaultImageFetcher(),
        configuration: FyreImageLoaderConfiguration = .default
    ) {
        self.fetcher = fetcher
        self.configuration = configuration
        self.state = Mutex(State())
    }

    /// Returns a previously decoded image synchronously if cached, updating LRU recency.
    public func cachedImage(for url: URL) -> FyreDecodedImage? {
        state.withLock { state in
            guard var entry = state.entries[url] else {
                return nil
            }
            entry.lastAccessTick = state.nextTick()
            state.entries[url] = entry
            return entry.image
        }
    }

    /// Number of decoded images currently retained in the in-memory LRU cache.
    public var cachedEntryCount: Int {
        state.withLock { $0.entries.count }
    }

    /// Total decoded bitmap bytes currently retained in the in-memory LRU cache.
    public var cachedByteCount: Int {
        state.withLock { $0.totalBytes }
    }

    /// Number of distinct URLs currently being fetched or decoded.
    public var inFlightRequestCount: Int {
        state.withLock { $0.inFlight.count }
    }

    /// Removes all cached images immediately (called on system memory pressure and engine shutdown).
    public func clearCache() {
        let evicted: [URL: CacheEntry] = state.withLock { state in
            let old = state.entries
            state.entries.removeAll(keepingCapacity: false)
            state.totalBytes = 0
            return old
        }
        withExtendedLifetime(evicted) {}
    }

    /// Cancels all in-flight fetches and evicts all cached entries.
    public func cancelAllAndClear() {
        let (evicted, tasks): ([URL: CacheEntry], [Task<FyreDecodedImage, any Error>]) = state.withLock { state in
            let old = state.entries
            state.entries.removeAll(keepingCapacity: false)
            state.totalBytes = 0
            let pending = state.inFlight.values.map(\.task)
            state.inFlight.removeAll(keepingCapacity: false)
            return (old, pending)
        }
        for task in tasks {
            task.cancel()
        }
        withExtendedLifetime(evicted) {}
    }

    /// Loads, decodes, and caches the image at `url`.
    ///
    /// Concurrent callers for the same `url` share a single underlying fetch + decode task.
    /// Cancelling one caller unblocks only that caller; the underlying fetch is cancelled
    /// only when all waiters for `url` have cancelled.
    public func loadImage(from url: URL) async throws -> FyreDecodedImage {
        if let cached = cachedImage(for: url) {
            return cached
        }
        try Task.checkCancellation()

        let signpost = FyreSignposts.beginInterval("ImageLoad")
        defer { FyreSignposts.endInterval("ImageLoad", signpost) }

        let (entryID, sharedTask) = acquireOrCreateInFlight(for: url)
        let released = Mutex<Bool>(false)

        let releaseWaiter: @Sendable () -> Void = { [weak self] in
            let shouldRelease = released.withLock { alreadyReleased -> Bool in
                if alreadyReleased { return false }
                alreadyReleased = true
                return true
            }
            guard shouldRelease else { return }
            self?.releaseInFlightWaiter(for: url, entryID: entryID)
        }

        return try await withTaskCancellationHandler {
            defer { releaseWaiter() }
            let image = try await sharedTask.value
            try Task.checkCancellation()
            return image
        } onCancel: {
            releaseWaiter()
        }
    }

    /// Decodes raw image bytes off the main actor using `ImageIO`, honoring EXIF orientation
    /// and downsampling when either dimension exceeds `maxPixelDimension`.
    public static func decodeImage(
        from data: Data,
        maxPixelDimension: Int = FyreImageLoaderConfiguration.default.maxPixelDimension
    ) throws -> FyreDecodedImage {
        guard !data.isEmpty else {
            throw FyreImageLoadError.emptyResponse
        }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            throw FyreImageLoadError.decodeFailed
        }

        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pixelWidth = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let pixelHeight = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let maxSide = max(pixelWidth, pixelHeight)
        let safeMaxDim = max(1, maxPixelDimension)

        let cgImage: CGImage?
        if maxSide > safeMaxDim {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: safeMaxDim,
                kCGImageSourceShouldCacheImmediately: true
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
        } else if orientation != 1, maxSide > 0 {
            let orientedOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
                kCGImageSourceShouldCacheImmediately: true
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, orientedOptions as CFDictionary)
        } else {
            let decodeOptions: [CFString: Any] = [
                kCGImageSourceShouldCacheImmediately: true
            ]
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary)
        }

        guard let decoded = cgImage else {
            throw FyreImageLoadError.decodeFailed
        }
        return FyreDecodedImage(cgImage: decoded)
    }

    // MARK: - Internal Coalescing & LRU Storage

    private func acquireOrCreateInFlight(for url: URL) -> (UUID, Task<FyreDecodedImage, any Error>) {
        state.withLock { state in
            if var existing = state.inFlight[url] {
                existing.activeWaiters += 1
                state.inFlight[url] = existing
                return (existing.id, existing.task)
            }

            let entryID = UUID()
            let fetcher = self.fetcher
            let config = self.configuration

            let task = Task.detached(priority: .userInitiated) { [weak self] () throws -> FyreDecodedImage in
                do {
                    let response = try await fetcher.fetchImageData(from: url, maxBytes: config.maxDownloadBytes)
                    try Task.checkCancellation()
                    if response.data.count > config.maxDownloadBytes {
                        throw FyreImageLoadError.responseTooLarge(limitBytes: config.maxDownloadBytes)
                    }
                    let decoded = try Self.decodeImage(
                        from: response.data,
                        maxPixelDimension: config.maxPixelDimension
                    )
                    self?.completeInFlight(url: url, entryID: entryID, decoded: decoded)
                    return decoded
                } catch {
                    self?.failInFlight(url: url, entryID: entryID, error: error)
                    throw error
                }
            }

            state.inFlight[url] = InFlightEntry(id: entryID, task: task, activeWaiters: 1)
            return (entryID, task)
        }
    }

    private func releaseInFlightWaiter(for url: URL, entryID: UUID) {
        let taskToCancel: Task<FyreDecodedImage, any Error>? = state.withLock { state in
            guard var entry = state.inFlight[url], entry.id == entryID else {
                return nil
            }
            entry.activeWaiters -= 1
            if entry.activeWaiters <= 0 {
                state.inFlight.removeValue(forKey: url)
                return entry.task
            }
            state.inFlight[url] = entry
            return nil
        }
        taskToCancel?.cancel()
    }

    private func completeInFlight(url: URL, entryID: UUID, decoded: FyreDecodedImage) {
        let evicted: [CacheEntry] = state.withLock { state in
            if state.inFlight[url]?.id == entryID {
                state.inFlight.removeValue(forKey: url)
            }
            return insertIntoCacheLocked(url: url, image: decoded, state: &state)
        }
        withExtendedLifetime(evicted) {}
    }

    private func failInFlight(url: URL, entryID: UUID, error: any Error) {
        state.withLock { state in
            if state.inFlight[url]?.id == entryID {
                state.inFlight.removeValue(forKey: url)
            }
        }
        if !(error is CancellationError) {
            FyreLoggers.network.debug(
                "Image load failed for \(url.absoluteString, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func insertIntoCacheLocked(
        url: URL,
        image: FyreDecodedImage,
        state: inout State
    ) -> [CacheEntry] {
        guard configuration.maxEntries > 0,
              configuration.maxMemoryBytes > 0,
              image.byteCost <= configuration.maxMemoryBytes else {
            return []
        }

        var evicted: [CacheEntry] = []

        if let existing = state.entries.removeValue(forKey: url) {
            state.totalBytes = max(0, state.totalBytes - existing.image.byteCost)
            evicted.append(existing)
        }

        let tick = state.nextTick()
        state.entries[url] = CacheEntry(image: image, lastAccessTick: tick)
        state.totalBytes += image.byteCost

        while state.entries.count > configuration.maxEntries
            || state.totalBytes > configuration.maxMemoryBytes
        {
            guard let oldestKey = state.entries.min(by: { $0.value.lastAccessTick < $1.value.lastAccessTick })?.key,
                  let removed = state.entries.removeValue(forKey: oldestKey) else {
                break
            }
            state.totalBytes = max(0, state.totalBytes - removed.image.byteCost)
            evicted.append(removed)
        }

        return evicted
    }
}

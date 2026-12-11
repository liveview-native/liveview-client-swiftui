import Foundation
import Observation
import os
import SwiftUI
import FyreBridge
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: - Deep Links & Universal Links

/// Validation and URL-rewriting policy for incoming Universal Links and custom URL schemes.
public struct FyreDeepLinkConfiguration: Sendable, Equatable {
    private static let defaultAllowedSchemes: Set<String> = ["https", "http"]
    private static let forbiddenSchemes: Set<String> = ["javascript", "vbscript", "data"]

    /// Allowed hosts for direct Universal Links (lowercased).
    ///
    /// When empty, any valid host matching ``allowedSchemes`` is permitted.
    public let allowedHosts: Set<String>

    /// Allowed URL schemes (lowercased). Defaults to `["https", "http"]`.
    public let allowedSchemes: Set<String>

    /// Maps custom URL schemes (lowercased, e.g. `"fyreapp"`) to trusted web origins
    /// (e.g. `https://shop.example.com`), safely rewriting `fyreapp://products/42?tab=specs`
    /// into `https://shop.example.com/products/42?tab=specs` while blocking path traversal.
    public let customSchemeToOrigin: [String: URL]

    /// Optional final transformation applied after scheme/host validation or custom-scheme rewriting.
    /// Return `nil` to reject the URL.
    public let transform: (@Sendable (URL) -> URL?)?

    private let transformToken: UUID?

    public init(
        allowedHosts: Set<String> = [],
        allowedSchemes: Set<String> = ["https", "http"],
        customSchemeToOrigin: [String: URL] = [:],
        transform: (@Sendable (URL) -> URL?)? = nil
    ) {
        self.allowedHosts = Set(
            allowedHosts
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        let normalizedSchemes = Set(
            allowedSchemes
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty && !Self.forbiddenSchemes.contains($0) }
        )
        self.allowedSchemes = normalizedSchemes.isEmpty ? Self.defaultAllowedSchemes : normalizedSchemes

        var normalizedOrigins: [String: URL] = [:]
        normalizedOrigins.reserveCapacity(customSchemeToOrigin.count)
        for (scheme, origin) in customSchemeToOrigin {
            let key = scheme.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, !Self.forbiddenSchemes.contains(key) else { continue }
            normalizedOrigins[key] = origin
        }
        self.customSchemeToOrigin = normalizedOrigins
        self.transform = transform
        self.transformToken = transform == nil ? nil : UUID()
    }

    public static func == (lhs: FyreDeepLinkConfiguration, rhs: FyreDeepLinkConfiguration) -> Bool {
        lhs.allowedHosts == rhs.allowedHosts
            && lhs.allowedSchemes == rhs.allowedSchemes
            && lhs.customSchemeToOrigin == rhs.customSchemeToOrigin
            && lhs.transformToken == rhs.transformToken
    }

    /// Validates and optionally rewrites `incomingURL`, returning `nil` if the URL is
    /// rejected by scheme, host allowlist, path-traversal checks, or ``transform``.
    public func resolve(_ incomingURL: URL) -> URL? {
        guard let components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: true),
              let rawScheme = components.scheme?.lowercased(),
              !rawScheme.isEmpty,
              !Self.forbiddenSchemes.contains(rawScheme)
        else {
            return nil
        }

        let candidate: URL
        if let mappedOrigin = customSchemeToOrigin[rawScheme] {
            guard let rewritten = rewriteCustomScheme(components, to: mappedOrigin) else {
                return nil
            }
            candidate = rewritten
        } else {
            guard allowedSchemes.contains(rawScheme) else {
                return nil
            }
            guard isValidDirectURL(components: components, scheme: rawScheme) else {
                return nil
            }
            if !allowedHosts.isEmpty {
                guard let host = components.host?.lowercased(), allowedHosts.contains(host) else {
                    return nil
                }
            }
            guard let resolved = components.url else {
                return nil
            }
            candidate = resolved
        }

        guard let transform else {
            return candidate
        }
        guard let transformed = transform(candidate) else {
            return nil
        }
        return validateFinalURL(transformed)
    }

    private func rewriteCustomScheme(_ incoming: URLComponents, to origin: URL) -> URL? {
        // Reject userinfo or port injection on custom scheme URLs (e.g. myapp://user:pass@host/path).
        guard incoming.user == nil, incoming.password == nil, incoming.port == nil else {
            return nil
        }

        guard var originComponents = URLComponents(url: origin, resolvingAgainstBaseURL: true),
              let originScheme = originComponents.scheme?.lowercased(),
              allowedSchemes.contains(originScheme),
              isValidDirectURL(components: originComponents, scheme: originScheme)
        else {
            return nil
        }

        var rawSegments: [String] = []

        if let rawHost = incoming.percentEncodedHost, !rawHost.isEmpty {
            guard let validatedHostSegment = Self.validatedPathSegment(rawHost) else {
                return nil
            }
            rawSegments.append(validatedHostSegment)
        }

        let rawPath = incoming.percentEncodedPath
        if Self.containsForbiddenRawSequence(rawPath) {
            return nil
        }
        if !rawPath.isEmpty {
            for rawPiece in rawPath.split(separator: "/", omittingEmptySubsequences: true) {
                guard let validated = Self.validatedPathSegment(String(rawPiece)) else {
                    return nil
                }
                rawSegments.append(validated)
            }
        }

        let originBasePath = originComponents.percentEncodedPath
        let trimmedBasePath: String
        if originBasePath == "/" || originBasePath.isEmpty {
            trimmedBasePath = ""
        } else if originBasePath.hasSuffix("/") {
            trimmedBasePath = String(originBasePath.dropLast())
        } else {
            trimmedBasePath = originBasePath
        }

        if rawSegments.isEmpty {
            originComponents.percentEncodedPath = trimmedBasePath.isEmpty ? "/" : trimmedBasePath
        } else {
            originComponents.percentEncodedPath = trimmedBasePath + "/" + rawSegments.joined(separator: "/")
        }

        if let query = incoming.percentEncodedQuery {
            guard !Self.containsNullOrControlBytes(query) else { return nil }
            originComponents.percentEncodedQuery = query
        }
        if let fragment = incoming.percentEncodedFragment {
            guard !Self.containsNullOrControlBytes(fragment) else { return nil }
            originComponents.percentEncodedFragment = fragment
        }

        guard let rewritten = originComponents.url else {
            return nil
        }

        // Verify standardized path cannot escape the origin's base path.
        if !trimmedBasePath.isEmpty {
            let expectedPrefix = (trimmedBasePath.removingPercentEncoding ?? trimmedBasePath)
            let standardizedPath = rewritten.standardized.path
            guard standardizedPath == expectedPrefix || standardizedPath.hasPrefix(expectedPrefix + "/") else {
                return nil
            }
        }

        return rewritten
    }

    private func isValidDirectURL(components: URLComponents, scheme: String) -> Bool {
        if scheme == "http" || scheme == "https" {
            guard let host = components.host, !host.isEmpty else {
                return false
            }
        }
        return true
    }

    private func validateFinalURL(_ url: URL) -> URL? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let scheme = components.scheme?.lowercased(),
              !scheme.isEmpty,
              !Self.forbiddenSchemes.contains(scheme),
              allowedSchemes.contains(scheme),
              isValidDirectURL(components: components, scheme: scheme)
        else {
            return nil
        }
        return components.url
    }

    private static func containsForbiddenRawSequence(_ value: String) -> Bool {
        let lower = value.lowercased()
        if lower.contains("\\") || lower.contains("%5c") || lower.contains("%00") || lower.contains("\0") {
            return true
        }
        return containsNullOrControlBytes(value)
    }

    private static func containsNullOrControlBytes(_ value: String) -> Bool {
        for scalar in value.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return true
            }
        }
        if let decoded = value.removingPercentEncoding {
            for scalar in decoded.unicodeScalars {
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    return true
                }
            }
        }
        return false
    }

    private static func validatedPathSegment(_ rawSegment: String) -> String? {
        guard !rawSegment.isEmpty, !containsForbiddenRawSequence(rawSegment) else {
            return nil
        }
        guard let decoded = rawSegment.removingPercentEncoding else {
            return nil
        }
        if decoded == "." || decoded == ".." {
            return nil
        }
        if decoded.contains("/") || decoded.contains("\\") || decoded.contains("\0") {
            return nil
        }
        // Reject double-encoded traversal markers such as `%252e%252e`.
        if let doublyDecoded = decoded.removingPercentEncoding,
           doublyDecoded == "." || doublyDecoded == ".." || doublyDecoded.contains("/") || doublyDecoded.contains("\\")
        {
            return nil
        }
        return rawSegment
    }
}

/// Resolves incoming deep links / Universal Links against a ``FyreDeepLinkConfiguration``
/// and navigates a ``FyreTabSession`` while logging rejected links to ``FyreLoggers/navigation``.
public struct FyreDeepLinkRouter: Sendable, Equatable {
    public let configuration: FyreDeepLinkConfiguration

    public init(configuration: FyreDeepLinkConfiguration = FyreDeepLinkConfiguration()) {
        self.configuration = configuration
    }

    /// Resolves `incomingURL` using ``configuration``.
    public func resolve(_ incomingURL: URL) -> URL? {
        configuration.resolve(incomingURL)
    }

    /// Resolves `incomingURL` and navigates `session` if accepted, or logs a warning to
    /// ``FyreLoggers/navigation`` if rejected.
    @MainActor
    @discardableResult
    public func handle(_ incomingURL: URL, session: FyreTabSession) -> URL? {
        guard let resolved = configuration.resolve(incomingURL) else {
            FyreLoggers.navigation.warning(
                "Rejected incoming deep link with scheme '\(incomingURL.scheme ?? "<none>", privacy: .public)' and host '\(incomingURL.host ?? "<none>", privacy: .public)'"
            )
            return nil
        }
        FyreLoggers.navigation.debug(
            "Navigating session \(session.id) to resolved deep link \(resolved.absoluteString, privacy: .public)"
        )
        session.navigate(to: resolved)
        return resolved
    }
}

/// SwiftUI modifier wiring `.onOpenURL` through ``FyreDeepLinkConfiguration``.
@MainActor
struct FyreDeepLinkModifier: ViewModifier {
    let configuration: FyreDeepLinkConfiguration
    let onResolve: @MainActor (URL) -> Void

    init(session: FyreTabSession, configuration: FyreDeepLinkConfiguration) {
        self.configuration = configuration
        self.onResolve = { resolvedURL in
            FyreLoggers.navigation.debug(
                "Navigating session \(session.id) to resolved deep link \(resolvedURL.absoluteString, privacy: .public)"
            )
            session.navigate(to: resolvedURL)
        }
    }

    init(
        configuration: FyreDeepLinkConfiguration,
        onResolve: @escaping @MainActor (URL) -> Void
    ) {
        self.configuration = configuration
        self.onResolve = onResolve
    }

    @discardableResult
    func handleIncomingURL(_ url: URL) -> URL? {
        guard let resolved = configuration.resolve(url) else {
            FyreLoggers.navigation.warning(
                "Rejected incoming deep link with scheme '\(url.scheme ?? "<none>", privacy: .public)' and host '\(url.host ?? "<none>", privacy: .public)'"
            )
            return nil
        }
        onResolve(resolved)
        return resolved
    }

    func body(content: Content) -> some View {
        content.onOpenURL { incomingURL in
            _ = handleIncomingURL(incomingURL)
        }
    }
}

extension View {
    /// Wires SwiftUI's `.onOpenURL` directly into `session.navigate(to:)` after validating
    /// and rewriting incoming URLs through `configuration`.
    public func fyreHandleDeepLinks(
        session: FyreTabSession,
        configuration: FyreDeepLinkConfiguration = FyreDeepLinkConfiguration()
    ) -> some View {
        modifier(FyreDeepLinkModifier(session: session, configuration: configuration))
    }

    /// Wires SwiftUI's `.onOpenURL` through `configuration`, invoking `onResolve` for
    /// accepted URLs and logging rejected deep links to ``FyreLoggers/navigation``.
    public func fyreHandleDeepLinks(
        configuration: FyreDeepLinkConfiguration = FyreDeepLinkConfiguration(),
        onResolve: @escaping @MainActor (URL) -> Void
    ) -> some View {
        modifier(FyreDeepLinkModifier(configuration: configuration, onResolve: onResolve))
    }
}

// MARK: - Multi-Window `window.open` Scene Support

/// Serializable scene payload representing a `window.open(...)` request, suitable for
/// SwiftUI's `WindowGroup(id:for: FyreWindowOpenRequest.self)` and `@Environment(\.openWindow)`.
public struct FyreWindowOpenRequest: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let url: URL
    public let targetName: String?
    public let features: String?

    public init(
        id: UUID = UUID(),
        url: URL,
        targetName: String? = nil,
        features: String? = nil
    ) {
        self.id = id
        self.url = url
        self.targetName = targetName
        self.features = features
    }
}

/// Coordinates `window.open` requests emitted through ``NavigationCoordinator/onWindowOpen``
/// with SwiftUI multi-window scenes (macOS, iPadOS/iOS, visionOS) or platform fallbacks (tvOS, watchOS).
@Observable
@MainActor
public final class FyreWindowCoordinator {
    private static let maxRetainedRequests = 64
    private static let forbiddenSchemes: Set<String> = ["javascript", "vbscript", "data"]

    /// Most recently dispatched window-open request, if any.
    public private(set) var latestRequest: FyreWindowOpenRequest?

    /// Queue of unconsumed window-open requests awaiting scene dispatch (bounded at 64).
    public private(set) var pendingRequests: [FyreWindowOpenRequest] = []

    /// Bounded recent history of all accepted window-open requests (capped at 64).
    public private(set) var requestHistory: [FyreWindowOpenRequest] = []

    /// Monotonically incremented on every accepted request so SwiftUI modifiers can react
    /// cleanly without overwriting ``onOpenRequest``.
    public private(set) var dispatchRevision: UInt64 = 0

    /// Optional callback invoked on `@MainActor` whenever a valid request is dispatched.
    @ObservationIgnored
    public var onOpenRequest: (@MainActor (FyreWindowOpenRequest) -> Void)?

    @ObservationIgnored
    private var boundNavigations: [ObjectIdentifier: WeakNavigationBox] = [:]

    private struct WeakNavigationBox {
        weak var value: NavigationCoordinator?
    }

    public init() {}

    /// Binds this coordinator to `session.navigation.onWindowOpen`.
    public func bind(to session: FyreTabSession) {
        bind(to: session.navigation)
    }

    /// Binds this coordinator to `navigation.onWindowOpen`.
    public func bind(to navigation: NavigationCoordinator) {
        pruneDeadNavigations()
        let key = ObjectIdentifier(navigation)
        boundNavigations[key] = WeakNavigationBox(value: navigation)
        navigation.onWindowOpen = { [weak self] url in
            self?.dispatch(url: url)
        }
    }

    /// Unbinds this coordinator from `session.navigation`.
    public func unbind(from session: FyreTabSession) {
        unbind(from: session.navigation)
    }

    /// Unbinds this coordinator from `navigation`.
    public func unbind(from navigation: NavigationCoordinator) {
        let key = ObjectIdentifier(navigation)
        if boundNavigations.removeValue(forKey: key) != nil {
            navigation.onWindowOpen = nil
        }
        pruneDeadNavigations()
    }

    /// Records and dispatches a new ``FyreWindowOpenRequest`` for `url`.
    ///
    /// Unsafe schemes (`javascript:`, `vbscript:`, `data:`) are rejected and logged.
    @discardableResult
    public func dispatch(
        url: URL,
        targetName: String? = nil,
        features: String? = nil
    ) -> FyreWindowOpenRequest? {
        guard let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty,
              !Self.forbiddenSchemes.contains(scheme)
        else {
            FyreLoggers.navigation.warning(
                "Rejected window.open request with unsafe or missing URL scheme '\(url.scheme ?? "<none>", privacy: .public)'"
            )
            return nil
        }

        let request = FyreWindowOpenRequest(
            url: url,
            targetName: targetName,
            features: features
        )
        latestRequest = request

        pendingRequests.append(request)
        if pendingRequests.count > Self.maxRetainedRequests {
            pendingRequests.removeFirst(pendingRequests.count - Self.maxRetainedRequests)
        }

        requestHistory.append(request)
        if requestHistory.count > Self.maxRetainedRequests {
            requestHistory.removeFirst(requestHistory.count - Self.maxRetainedRequests)
        }

        dispatchRevision &+= 1
        FyreLoggers.navigation.debug(
            "Dispatched window.open request \(request.id.uuidString, privacy: .public) for \(url.absoluteString, privacy: .public)"
        )
        onOpenRequest?(request)
        return request
    }

    /// Removes and returns the pending request with `id`, if present.
    @discardableResult
    public func consumePendingRequest(id: UUID) -> FyreWindowOpenRequest? {
        guard let index = pendingRequests.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return pendingRequests.remove(at: index)
    }

    /// Removes and returns all pending requests in FIFO order.
    @discardableResult
    public func consumeAllPendingRequests() -> [FyreWindowOpenRequest] {
        guard !pendingRequests.isEmpty else { return [] }
        let drained = pendingRequests
        pendingRequests.removeAll()
        return drained
    }

    /// Clears all unconsumed pending requests.
    public func clearPendingRequests() {
        pendingRequests.removeAll()
    }

    private func pruneDeadNavigations() {
        let deadKeys = boundNavigations.compactMap { key, box in
            box.value == nil ? key : nil
        }
        for key in deadKeys {
            boundNavigations.removeValue(forKey: key)
        }
    }
}

/// Alias matching multi-window scene documentation naming.
public typealias FyreWindowManager = FyreWindowCoordinator

extension EnvironmentValues {
    /// Optional ``FyreWindowCoordinator`` injected into the SwiftUI environment.
    @Entry public var fyreWindowCoordinator: FyreWindowCoordinator? = nil
}

@MainActor
private struct FyreWindowOpenSupportModifier: ViewModifier {
    let session: FyreTabSession
    let windowID: String
    let externalCoordinator: FyreWindowCoordinator?
    let fallback: (@MainActor (FyreWindowOpenRequest) -> Void)?

    @State private var ownedCoordinator = FyreWindowCoordinator()
    @Environment(\.fyreWindowCoordinator) private var environmentCoordinator
    #if os(macOS) || os(iOS) || os(visionOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    private var activeCoordinator: FyreWindowCoordinator {
        externalCoordinator ?? environmentCoordinator ?? ownedCoordinator
    }

    func body(content: Content) -> some View {
        let coordinator = activeCoordinator
        content
            .onAppear {
                coordinator.bind(to: session)
                drainPendingRequests(from: coordinator)
            }
            .onChange(of: session.id) { _, _ in
                coordinator.bind(to: session)
            }
            .onDisappear {
                coordinator.unbind(from: session)
            }
            .onChange(of: coordinator.dispatchRevision) { _, _ in
                drainPendingRequests(from: coordinator)
            }
    }

    private func drainPendingRequests(from coordinator: FyreWindowCoordinator) {
        let requests = coordinator.consumeAllPendingRequests()
        guard !requests.isEmpty else { return }

        #if os(macOS) || os(iOS) || os(visionOS)
        for request in requests {
            openWindow(id: windowID, value: request)
        }
        #else
        for request in requests {
            if let fallback {
                fallback(request)
            } else {
                FyreLoggers.navigation.info(
                    "Multi-window scenes are unavailable on this platform; opening \(request.url.absoluteString, privacy: .public) in-place"
                )
                session.navigate(to: request.url)
            }
        }
        #endif
    }
}

extension View {
    /// Connects `session.navigation.onWindowOpen` to SwiftUI's `@Environment(\.openWindow)`
    /// (`WindowGroup(id: windowID, for: FyreWindowOpenRequest.self)`) on macOS, iOS, and visionOS,
    /// falling back gracefully to `fallback` (or in-place navigation) on tvOS and watchOS.
    public func fyreWindowOpenSupport(
        session: FyreTabSession,
        windowID: String,
        coordinator: FyreWindowCoordinator? = nil,
        fallback: (@MainActor (FyreWindowOpenRequest) -> Void)? = nil
    ) -> some View {
        modifier(
            FyreWindowOpenSupportModifier(
                session: session,
                windowID: windowID,
                externalCoordinator: coordinator,
                fallback: fallback
            )
        )
    }
}

// MARK: - State Restoration (`@SceneStorage` + `NSUserActivity`)

/// Codable, finite scroll offset snapshot stored inside ``FyreRestorableSessionState``.
public struct FyreSavedScrollOffset: Codable, Sendable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x.isFinite ? max(0, x) : 0
        self.y = y.isFinite ? max(0, y) : 0
    }

    #if canImport(CoreGraphics)
    public init(_ point: CGPoint) {
        self.init(x: Double(point.x), y: Double(point.y))
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
    #endif

    private enum CodingKeys: String, CodingKey {
        case x
        case y
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedX = try container.decode(Double.self, forKey: .x)
        let decodedY = try container.decode(Double.self, forKey: .y)
        guard decodedX.isFinite, decodedY.isFinite else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "Scroll offset coordinates must be finite numbers."
                )
            )
        }
        self.x = max(0, decodedX)
        self.y = max(0, decodedY)
    }
}

/// Errors reported by strict state-restoration encoding or decoding.
public enum FyreStateRestorationError: Error, Sendable, Equatable {
    case payloadTooLarge(byteCount: Int, limit: Int)
    case unsupportedSchemaVersion(Int)
    case unsafeURLScheme(String?)
    case corruptPayload
}

/// Bounded, `Codable` snapshot of a tab session's restorable URL, title, and scroll offsets.
///
/// Payloads larger than ``maxEncodedByteCount`` (64 KB), corrupt JSON blobs, unsupported
/// schema versions, and unsafe URL schemes (`javascript:`, `file:`, `data:`, `vbscript:`)
/// are cleanly rejected during both encoding and decoding.
public struct FyreRestorableSessionState: Codable, Sendable, Equatable {
    /// Current serialized schema version.
    public static let currentSchemaVersion: Int = 1

    /// Maximum allowed encoded payload size in bytes (64 KB).
    public static let maxEncodedByteCount: Int = 65_536

    /// `NSUserActivity.userInfo` key storing encoded ``FyreRestorableSessionState`` data.
    public static let userActivityStateKey: String = "dev.fyre.swiftui.restorableSessionState"

    private static let maxCapturedScrollContainers = 64
    private static let forbiddenSchemes: Set<String> = ["javascript", "vbscript", "data", "file"]

    public let schemaVersion: Int
    public var currentURL: URL
    public var title: String?
    public var scrollOffsets: [String: FyreSavedScrollOffset]
    public var timestamp: Date

    public init(
        currentURL: URL,
        title: String? = nil,
        scrollOffsets: [String: FyreSavedScrollOffset] = [:],
        timestamp: Date = Date(),
        schemaVersion: Int = Self.currentSchemaVersion
    ) {
        self.schemaVersion = schemaVersion
        self.currentURL = currentURL
        self.title = title
        self.scrollOffsets = scrollOffsets
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case currentURL
        case title
        case scrollOffsets
        case timestamp
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        guard version == Self.currentSchemaVersion else {
            throw FyreStateRestorationError.unsupportedSchemaVersion(version)
        }
        let url = try container.decode(URL.self, forKey: .currentURL)
        guard Self.isSafeRestorableURL(url) else {
            throw FyreStateRestorationError.unsafeURLScheme(url.scheme)
        }
        let title = try container.decodeIfPresent(String.self, forKey: .title)
        let scrollOffsets = try container.decodeIfPresent([String: FyreSavedScrollOffset].self, forKey: .scrollOffsets) ?? [:]
        let timestamp = try container.decode(Date.self, forKey: .timestamp)
        guard timestamp.timeIntervalSinceReferenceDate.isFinite else {
            throw FyreStateRestorationError.corruptPayload
        }

        self.schemaVersion = version
        self.currentURL = url
        self.title = title
        self.scrollOffsets = scrollOffsets
        self.timestamp = timestamp
    }

    /// Encodes this state to JSON, returning `nil` if the URL is unsafe or the resulting
    /// payload exceeds ``maxEncodedByteCount`` (64 KB).
    public func encodedData() -> Data? {
        try? encodedDataStrict()
    }

    /// Encodes this state to JSON, throwing ``FyreStateRestorationError`` on validation or size failure.
    public func encodedDataStrict(maxByteCount: Int = Self.maxEncodedByteCount) throws -> Data {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw FyreStateRestorationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard Self.isSafeRestorableURL(currentURL) else {
            throw FyreStateRestorationError.unsafeURLScheme(currentURL.scheme)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= maxByteCount else {
            throw FyreStateRestorationError.payloadTooLarge(byteCount: data.count, limit: maxByteCount)
        }
        return data
    }

    /// Decodes a ``FyreRestorableSessionState`` from `data`, cleanly returning `nil` for
    /// empty, oversized (>64 KB), corrupt, unsupported-version, or unsafe-URL payloads.
    public static func decode(from data: Data) -> FyreRestorableSessionState? {
        try? decodeStrict(from: data)
    }

    /// Decodes a ``FyreRestorableSessionState`` from `data`, throwing typed validation errors.
    public static func decodeStrict(
        from data: Data,
        maxByteCount: Int = Self.maxEncodedByteCount
    ) throws -> FyreRestorableSessionState {
        guard !data.isEmpty else {
            throw FyreStateRestorationError.corruptPayload
        }
        guard data.count <= maxByteCount else {
            throw FyreStateRestorationError.payloadTooLarge(byteCount: data.count, limit: maxByteCount)
        }
        do {
            let decoded = try JSONDecoder().decode(FyreRestorableSessionState.self, from: data)
            guard decoded.schemaVersion == Self.currentSchemaVersion else {
                throw FyreStateRestorationError.unsupportedSchemaVersion(decoded.schemaVersion)
            }
            guard Self.isSafeRestorableURL(decoded.currentURL) else {
                throw FyreStateRestorationError.unsafeURLScheme(decoded.currentURL.scheme)
            }
            return decoded
        } catch let error as FyreStateRestorationError {
            throw error
        } catch {
            throw FyreStateRestorationError.corruptPayload
        }
    }

    /// Captures the active URL, title, and current scroll container offsets from `session`.
    @MainActor
    public static func capture(from session: FyreTabSession) -> FyreRestorableSessionState? {
        guard let activeEntry = activeNavigationEntry(in: session.navigation),
              isSafeRestorableURL(activeEntry.url)
        else {
            return nil
        }

        var offsets: [String: FyreSavedScrollOffset] = [:]
        if let root = session.store.root {
            var stack: [FyreNode] = [root]
            while let node = stack.popLast(), offsets.count < Self.maxCapturedScrollContainers {
                if node.kind == .element && node.tagName == "ScrollView",
                   let metrics = session.geometry.scrollPosition(for: node.id),
                   metrics.offsetX > 0 || metrics.offsetY > 0
                {
                    let key = scrollContainerKey(for: node)
                    offsets[key] = FyreSavedScrollOffset(x: metrics.offsetX, y: metrics.offsetY)
                }
                if !node.children.isEmpty {
                    for child in node.children.reversed() {
                        stack.append(child)
                    }
                }
            }
        }

        return FyreRestorableSessionState(
            currentURL: activeEntry.url,
            title: activeEntry.title,
            scrollOffsets: offsets,
            timestamp: Date()
        )
    }

    @MainActor
    static func activeNavigationEntry(in navigation: NavigationCoordinator) -> NavigationCoordinator.StackEntry? {
        navigation.activeFullScreenCover
            ?? navigation.activeSheet
            ?? navigation.path.last
            ?? navigation.rootEntry
    }

    @MainActor
    static func scrollContainerKey(for node: FyreNode) -> String {
        if let explicitID = node.explicitID, !explicitID.isEmpty {
            return "id:\(explicitID)"
        }
        return "node:\(node.id)"
    }

    static func isSafeRestorableURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty,
              !Self.forbiddenSchemes.contains(scheme)
        else {
            return false
        }
        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty else {
                return false
            }
        }
        return true
    }
}

/// Deterministic coordinator for persisting and restoring ``FyreRestorableSessionState``
/// across scene relaunches (used internally by `.fyreStateRestoration(...)` and testable directly).
@MainActor
public final class FyreSessionStateRestorer {
    private var hasAttemptedRestore: Bool = false
    private var pendingScrollOffsets: [String: FyreSavedScrollOffset] = [:]

    public init() {}

    /// Captures and encodes `session`'s active state for persistence.
    public func captureEncodedData(from session: FyreTabSession) -> Data? {
        guard let state = FyreRestorableSessionState.capture(from: session) else {
            return nil
        }
        guard let data = state.encodedData() else {
            FyreLoggers.navigation.warning(
                "Skipped persisting session state exceeding \(FyreRestorableSessionState.maxEncodedByteCount) bytes"
            )
            return nil
        }
        return data
    }

    /// Restores a previously persisted session URL into `session` on initial relaunch when
    /// `explicitOverrideURL == nil` and the current URL is unset or still equals `defaultURL`.
    @discardableResult
    public func restoreIfNeeded(
        into session: FyreTabSession,
        from storedData: Data?,
        defaultURL: URL? = nil,
        explicitOverrideURL: URL? = nil,
        maxAge: TimeInterval? = nil,
        now: Date = Date()
    ) -> FyreRestorableSessionState? {
        guard !hasAttemptedRestore else { return nil }
        hasAttemptedRestore = true

        guard explicitOverrideURL == nil else {
            return nil
        }
        guard let storedData, let restored = FyreRestorableSessionState.decode(from: storedData) else {
            return nil
        }
        if let maxAge, maxAge >= 0, now.timeIntervalSince(restored.timestamp) > maxAge {
            return nil
        }

        let currentURL = FyreRestorableSessionState.activeNavigationEntry(in: session.navigation)?.url
        let canRestoreURL = (currentURL == nil || currentURL == defaultURL)
        guard canRestoreURL else {
            return nil
        }

        pendingScrollOffsets = restored.scrollOffsets
        if restored.currentURL != currentURL {
            FyreLoggers.navigation.info(
                "Restoring session \(session.id) to persisted URL \(restored.currentURL.absoluteString, privacy: .public)"
            )
            session.navigate(to: restored.currentURL)
        } else {
            applyPendingScrollOffsetsIfPossible(to: session)
        }
        return restored
    }

    /// Applies any pending restored scroll offsets once matching `<ScrollView>` nodes are mounted.
    public func applyPendingScrollOffsetsIfPossible(to session: FyreTabSession) {
        guard !pendingScrollOffsets.isEmpty, let root = session.store.root else { return }

        var matchedKeys: [String] = []
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            if node.kind == .element && node.tagName == "ScrollView" {
                let key = FyreRestorableSessionState.scrollContainerKey(for: node)
                if let saved = pendingScrollOffsets[key] {
                    session.scrollTo(containerNodeID: node.id, x: saved.x, y: saved.y, animated: false)
                    matchedKeys.append(key)
                }
            }
            if !node.children.isEmpty {
                for child in node.children.reversed() {
                    stack.append(child)
                }
            }
        }

        for key in matchedKeys {
            pendingScrollOffsets.removeValue(forKey: key)
        }
    }

    /// Extracts a restorable URL from an incoming `NSUserActivity` (from Handoff or Spotlight)
    /// and navigates `session` if valid.
    @discardableResult
    public func continueUserActivity(_ activity: NSUserActivity, into session: FyreTabSession) -> URL? {
        if let stateData = activity.userInfo?[FyreRestorableSessionState.userActivityStateKey] as? Data,
           let restored = FyreRestorableSessionState.decode(from: stateData)
        {
            pendingScrollOffsets = restored.scrollOffsets
            session.navigate(to: restored.currentURL)
            return restored.currentURL
        }
        if let webpageURL = activity.webpageURL,
           FyreRestorableSessionState.isSafeRestorableURL(webpageURL)
        {
            session.navigate(to: webpageURL)
            return webpageURL
        }
        return nil
    }
}

@MainActor
private struct FyreStateRestorationModifier: ViewModifier {
    private struct NavigationFingerprint: Equatable {
        let entryKey: String?
        let url: URL?
        let title: String?
        let entryIndex: Int
    }

    let session: FyreTabSession
    let defaultURL: URL?
    let explicitOverrideURL: URL?
    let activityType: String?
    let maxAge: TimeInterval?

    @SceneStorage private var storedStateData: Data?
    @State private var restorer = FyreSessionStateRestorer()
    @Environment(\.scenePhase) private var scenePhase

    init(
        session: FyreTabSession,
        storageKey: String,
        defaultURL: URL?,
        explicitOverrideURL: URL?,
        activityType: String?,
        maxAge: TimeInterval?
    ) {
        self.session = session
        self.defaultURL = defaultURL
        self.explicitOverrideURL = explicitOverrideURL
        self.activityType = activityType
        self.maxAge = maxAge
        self._storedStateData = SceneStorage(storageKey)
    }

    private var navigationFingerprint: NavigationFingerprint {
        let activeEntry = FyreRestorableSessionState.activeNavigationEntry(in: session.navigation)
        return NavigationFingerprint(
            entryKey: session.navigation.activeEntryKey,
            url: activeEntry?.url,
            title: activeEntry?.title,
            entryIndex: session.navigation.currentEntryIndex
        )
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let fingerprint = navigationFingerprint
        let baseContent = content
            .onAppear {
                _ = restorer.restoreIfNeeded(
                    into: session,
                    from: storedStateData,
                    defaultURL: defaultURL,
                    explicitOverrideURL: explicitOverrideURL,
                    maxAge: maxAge
                )
            }
            .onChange(of: fingerprint) { _, _ in
                persistCurrentState()
                restorer.applyPendingScrollOffsetsIfPossible(to: session)
            }
            .onChange(of: session.store.lastSequence) { _, _ in
                restorer.applyPendingScrollOffsetsIfPossible(to: session)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .inactive || newPhase == .background {
                    persistCurrentState()
                }
            }

        #if !os(tvOS) && !os(watchOS)
        if let activityType, !activityType.isEmpty {
            baseContent
                .userActivity(activityType, isActive: fingerprint.url != nil) { activity in
                    configureUserActivity(activity)
                }
                .onContinueUserActivity(activityType) { activity in
                    _ = restorer.continueUserActivity(activity, into: session)
                }
        } else {
            baseContent
        }
        #else
        baseContent
        #endif
    }

    private func persistCurrentState() {
        if let encoded = restorer.captureEncodedData(from: session) {
            storedStateData = encoded
        }
    }

    #if !os(tvOS) && !os(watchOS)
    private func configureUserActivity(_ activity: NSUserActivity) {
        guard let state = FyreRestorableSessionState.capture(from: session) else {
            return
        }
        activity.title = state.title ?? state.currentURL.host ?? state.currentURL.absoluteString
        let scheme = state.currentURL.scheme?.lowercased()
        if scheme == "https" || scheme == "http" {
            activity.webpageURL = state.currentURL
        }
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = true
        activity.targetContentIdentifier = state.currentURL.absoluteString
        if let encoded = state.encodedData() {
            activity.addUserInfoEntries(from: [
                FyreRestorableSessionState.userActivityStateKey: encoded,
            ])
        }
    }
    #endif
}

extension View {
    /// Persists `session`'s active URL, title, and scroll offsets in `@SceneStorage` whenever
    /// navigation updates or the scene backgrounds, restoring on relaunch when no explicit
    /// override URL is supplied. Optionally advertises and continues an `NSUserActivity`
    /// for Handoff, Spotlight, and macOS/iPadOS/visionOS scene restoration.
    public func fyreStateRestoration(
        session: FyreTabSession,
        storageKey: String = "fyre.restoredSessionState",
        defaultURL: URL? = nil,
        explicitOverrideURL: URL? = nil,
        activityType: String? = nil,
        maxAge: TimeInterval? = nil
    ) -> some View {
        modifier(
            FyreStateRestorationModifier(
                session: session,
                storageKey: storageKey,
                defaultURL: defaultURL,
                explicitOverrideURL: explicitOverrideURL,
                activityType: activityType,
                maxAge: maxAge
            )
        )
    }
}

// MARK: - Offline & Reconnect UX

/// Shared retry and reconnect policy used by ``FyreOfflineBannerView`` and ``FyreView``.
@MainActor
public enum FyreReconnectPolicy {
    /// Performs a manual retry: retries ``FyreTabSession/lastFailedNavigationURL`` if set,
    /// otherwise calls ``FyreTabSession/reload()``.
    public static func retry(_ session: FyreTabSession) {
        if let failedURL = session.lastFailedNavigationURL {
            FyreLoggers.network.info(
                "Retrying failed navigation to \(failedURL.absoluteString, privacy: .public)"
            )
            session.navigate(to: failedURL)
        } else {
            FyreLoggers.network.info("Reloading session \(session.id) on user retry")
            session.reload()
        }
    }

    /// Handles an offline -> online transition for `session`.
    ///
    /// Automatically retries ``FyreTabSession/lastFailedNavigationURL``, reloads errored or
    /// disconnected sessions, or reloads healthy connected sessions ONLY when
    /// `autoReloadOnReconnect` is explicitly `true` (preserving offline-first PWA state).
    @discardableResult
    public static func handleReconnect(
        session: FyreTabSession,
        autoReloadOnReconnect: Bool
    ) -> Bool {
        if let failedURL = session.lastFailedNavigationURL {
            FyreLoggers.network.info(
                "Connection restored; auto-retrying failed navigation to \(failedURL.absoluteString, privacy: .public)"
            )
            session.navigate(to: failedURL)
            return true
        }
        if session.lastNavigationError != nil || session.lastNavigationFailure != nil {
            FyreLoggers.network.info(
                "Connection restored; auto-reloading session \(session.id) after navigation error"
            )
            session.reload()
            return true
        }
        switch session.connectionState {
        case .disconnected, .error:
            FyreLoggers.network.info(
                "Connection restored; auto-reloading disconnected/errored session \(session.id)"
            )
            session.reload()
            return true
        case .launch, .connecting, .connected:
            break
        }
        if autoReloadOnReconnect {
            FyreLoggers.network.info(
                "Connection restored; auto-reloading session \(session.id)"
            )
            session.reload()
            return true
        }
        return false
    }
}

/// Non-blocking top banner rendered cleanly while ``FyreReachabilityMonitor/isConnected`` is
/// `false` and the session is not already serving a connected offline-first PWA body or custom
/// VML §3.3 `<template rel="disconnected">` overlay.
///
/// Always keeps a zero-sized observer mounted to start `reachability`, forward snapshots to
/// `session.engine.setNetworkReachability(_:)`, and auto-retry failed or disconnected sessions
/// on offline -> online transitions.
@MainActor
public struct FyreOfflineBannerView: View {
    public let session: FyreTabSession
    public let reachability: FyreReachabilityMonitor
    public let autoReloadOnReconnect: Bool
    public let showWhenConnected: Bool
    public let onRetry: (@MainActor () -> Void)?

    public init(
        session: FyreTabSession,
        reachability: FyreReachabilityMonitor,
        autoReloadOnReconnect: Bool = false,
        showWhenConnected: Bool = false,
        onRetry: (@MainActor () -> Void)? = nil
    ) {
        self.session = session
        self.reachability = reachability
        self.autoReloadOnReconnect = autoReloadOnReconnect
        self.showWhenConnected = showWhenConnected
        self.onRetry = onRetry
    }

    /// Executes the banner's manual retry action directly (retries `lastFailedNavigationURL`
    /// or falls back to `session.reload()`).
    public func triggerManualRetry() {
        if let onRetry {
            onRetry()
        } else {
            FyreReconnectPolicy.retry(session)
        }
    }

    private var shouldShowBanner: Bool {
        let _ = session.engine.lifecycleTemplates.revision
        guard !reachability.isConnected else { return false }
        let shouldSurfaceOffline = showWhenConnected
            || session.connectionState != .connected
            || !session.hasRenderedBody
        guard shouldSurfaceOffline else { return false }
        let hasCustomDisconnectedTemplate = session.engine.lifecycleTemplates.template(
            for: .disconnected,
            origin: session.activeOrigin
        ) != nil
        return !hasCustomDisconnectedTemplate
    }

    public var body: some View {
        let currentReachability = reachability.currentSnapshot

        // Keep a zero-sized concrete observer node mounted at all times so `onAppear`,
        // `onChange(of: currentReachability)`, and `onChange(of: reconnectRevision)` fire
        // reliably even while initially online and at the exact moment `isConnected` flips.
        SwiftUI.ZStack(alignment: .top) {
            SwiftUI.Color.clear
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear {
                    reachability.startIfNeeded()
                    session.engine.setNetworkReachability(reachability.currentSnapshot)
                }
                .onChange(of: currentReachability) { _, newSnapshot in
                    session.engine.setNetworkReachability(newSnapshot)
                }
                .onChange(of: reachability.reconnectRevision) { _, _ in
                    _ = FyreReconnectPolicy.handleReconnect(
                        session: session,
                        autoReloadOnReconnect: autoReloadOnReconnect
                    )
                }

            if shouldShowBanner {
                SwiftUI.HStack(spacing: 10) {
                    SwiftUI.Image(systemName: "wifi.slash")
                        .foregroundStyle(.orange)
                    SwiftUI.Text("Offline — waiting for connection")
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    SwiftUI.Spacer(minLength: 8)
                    SwiftUI.Button("Retry") {
                        triggerManualRetry()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("fyre.offline.retry")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    .regularMaterial,
                    in: SwiftUI.RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .shadow(radius: 4)
                .padding(.top, 10)
                .padding(.horizontal, 14)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("fyre.offline.banner")
            }
        }
    }
}

/// Startup-phase offline banner and reconnect observer used when `FyreView` has not yet
/// opened a ``FyreTabSession`` (for example, when initial tab creation failed while offline).
@MainActor
struct FyreStartupOfflineBannerView: View {
    let engine: FyreEngine
    let reachability: FyreReachabilityMonitor
    let hasStartupError: Bool
    let autoReloadOnReconnect: Bool
    let suppressBanner: Bool
    let onRetry: @MainActor () -> Void

    init(
        engine: FyreEngine,
        reachability: FyreReachabilityMonitor,
        hasStartupError: Bool,
        autoReloadOnReconnect: Bool,
        suppressBanner: Bool = false,
        onRetry: @escaping @MainActor () -> Void
    ) {
        self.engine = engine
        self.reachability = reachability
        self.hasStartupError = hasStartupError
        self.autoReloadOnReconnect = autoReloadOnReconnect
        self.suppressBanner = suppressBanner
        self.onRetry = onRetry
    }

    var body: some View {
        let currentReachability = reachability.currentSnapshot

        SwiftUI.ZStack(alignment: .top) {
            SwiftUI.Color.clear
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear {
                    reachability.startIfNeeded()
                    engine.setNetworkReachability(reachability.currentSnapshot)
                }
                .onChange(of: currentReachability) { _, newSnapshot in
                    engine.setNetworkReachability(newSnapshot)
                }
                .onChange(of: reachability.reconnectRevision) { _, _ in
                    if hasStartupError || autoReloadOnReconnect {
                        onRetry()
                    }
                }

            if !reachability.isConnected && !suppressBanner {
                SwiftUI.HStack(spacing: 10) {
                    SwiftUI.Image(systemName: "wifi.slash")
                        .foregroundStyle(.orange)
                    SwiftUI.Text("Offline — waiting for connection")
                        .font(.caption)
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    SwiftUI.Spacer(minLength: 8)
                    SwiftUI.Button("Retry") {
                        onRetry()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("fyre.offline.retry")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    .regularMaterial,
                    in: SwiftUI.RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .shadow(radius: 4)
                .padding(.top, 10)
                .padding(.horizontal, 14)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("fyre.offline.banner")
            }
        }
    }
}

extension View {
    /// Attaches a non-blocking top ``FyreOfflineBannerView`` and offline -> online auto-retry
    /// behavior for `session`.
    public func fyreOfflineSupport(
        session: FyreTabSession,
        reachability: FyreReachabilityMonitor,
        autoReloadOnReconnect: Bool = false,
        showWhenConnected: Bool = false
    ) -> some View {
        overlay(alignment: .top) {
            FyreOfflineBannerView(
                session: session,
                reachability: reachability,
                autoReloadOnReconnect: autoReloadOnReconnect,
                showWhenConnected: showWhenConnected
            )
        }
    }
}

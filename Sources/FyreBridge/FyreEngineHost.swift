import Foundation

/// Canonical capability identifiers registered in ``FyreElementRegistry`` and routed
/// through Crane's optional Host Capability VTable (`crane_host_capabilities_t`).
public enum FyreCapabilityID {
    public static let clipboard = "fyre.clipboard"
    public static let filePicker = "fyre.filePicker"
    public static let share = "fyre.share"
    public static let haptics = "fyre.haptics"
    public static let geolocation = "fyre.geolocation"
    public static let motion = "fyre.motion"
    public static let notifications = "fyre.notifications"
}

/// Base protocol for host-provided native capabilities exposed to the engine.
public protocol FyreCapabilityProvider: Sendable {
    var capabilityID: String { get }
}

/// Clipboard read/write capability.
public protocol FyreClipboardCapability: FyreCapabilityProvider {
    func readString() async -> String?
    func writeString(_ value: String) async -> Bool
}

/// Native file picker capability.
public protocol FyreFilePickerCapability: FyreCapabilityProvider {
    func pickFiles(accept: [String], multiple: Bool) async -> [URL]
}

/// System share sheet capability.
public protocol FyreShareCapability: FyreCapabilityProvider {
    func share(title: String?, text: String?, url: URL?) async -> Bool
}

/// Geographic coordinates returned by ``FyreGeolocationCapability``.
public struct FyreGeolocationCoordinates: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    public let accuracy: Double
    public let altitude: Double?
    public let altitudeAccuracy: Double?
    public let heading: Double?
    public let speed: Double?

    public init(
        latitude: Double,
        longitude: Double,
        accuracy: Double = 0,
        altitude: Double? = nil,
        altitudeAccuracy: Double? = nil,
        heading: Double? = nil,
        speed: Double? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.altitude = altitude
        self.altitudeAccuracy = altitudeAccuracy
        self.heading = heading
        self.speed = speed
    }
}

/// Device geolocation capability.
public protocol FyreGeolocationCapability: FyreCapabilityProvider {
    func requestCurrentPosition() async -> FyreGeolocationCoordinates?
}

/// Local notification capability.
public protocol FyreNotificationCapability: FyreCapabilityProvider {
    func requestPermission() async -> Bool
    func post(title: String, body: String) async
}

/// Tactile haptics feedback capability.
public protocol FyreHapticsCapability: FyreCapabilityProvider {
    func trigger(kind: String) async
}

/// Instantaneous device motion & orientation sample returned by ``FyreMotionCapability``.
public struct FyreDeviceMotionSnapshot: Sendable, Equatable {
    public let accelerationX: Double
    public let accelerationY: Double
    public let accelerationZ: Double
    public let rotationRateAlpha: Double
    public let rotationRateBeta: Double
    public let rotationRateGamma: Double
    public let attitudeRoll: Double
    public let attitudePitch: Double
    public let attitudeYaw: Double
    public let timestamp: Double

    public init(
        accelerationX: Double = 0,
        accelerationY: Double = 0,
        accelerationZ: Double = 0,
        rotationRateAlpha: Double = 0,
        rotationRateBeta: Double = 0,
        rotationRateGamma: Double = 0,
        attitudeRoll: Double = 0,
        attitudePitch: Double = 0,
        attitudeYaw: Double = 0,
        timestamp: Double = 0
    ) {
        self.accelerationX = accelerationX
        self.accelerationY = accelerationY
        self.accelerationZ = accelerationZ
        self.rotationRateAlpha = rotationRateAlpha
        self.rotationRateBeta = rotationRateBeta
        self.rotationRateGamma = rotationRateGamma
        self.attitudeRoll = attitudeRoll
        self.attitudePitch = attitudePitch
        self.attitudeYaw = attitudeYaw
        self.timestamp = timestamp
    }
}

/// Device motion & orientation capability (`DeviceMotionEvent` / `DeviceOrientationEvent`).
public protocol FyreMotionCapability: FyreCapabilityProvider {
    func requestCurrentMotion() async -> FyreDeviceMotionSnapshot?
}

/// Raw image payload fetched by a ``FyreImageResourceFetcher``.
public struct FyreImageFetchResponse: Sendable, Equatable {
    public let data: Data
    public let mimeType: String?
    public let statusCode: Int?

    public init(data: Data, mimeType: String? = nil, statusCode: Int? = nil) {
        self.data = data
        self.mimeType = mimeType
        self.statusCode = statusCode
    }
}

/// Fetches raw image bytes for `<AsyncImage>` and native media surfaces.
///
/// Hosts backed by Crane can provide an implementation wired to the browser profile's
/// authenticated network stack (cookies, TLS trust store, proxies); otherwise
/// `FyreSwiftUI` falls back to its built-in `URLSession` fetcher.
public protocol FyreImageResourceFetcher: Sendable {
    func fetchImageData(from url: URL, maxBytes: Int) async throws -> FyreImageFetchResponse
}

/// Raw font payload fetched by a ``FyreFontResourceFetcher``.
public struct FyreFontFetchResponse: Sendable, Equatable {
    public let data: Data
    public let mimeType: String?
    public let statusCode: Int?
    public let eTag: String?

    public init(data: Data, mimeType: String? = nil, statusCode: Int? = nil, eTag: String? = nil) {
        self.data = data
        self.mimeType = mimeType
        self.statusCode = statusCode
        self.eTag = eTag
    }
}

/// Fetches raw font bytes (`.ttf`, `.otf`, `.ttc`) for remote `@font-face` / `<FontFace>` declarations.
///
/// Hosts backed by Crane can supply an implementation wired to the browser profile's authenticated
/// HTTP stack (and WOFF/WOFF2 decoder); otherwise `FyreSwiftUI` falls back to its built-in
/// `URLSession` streaming fetcher.
public protocol FyreFontResourceFetcher: Sendable {
    func fetchFontData(from url: URL, maxBytes: Int) async throws -> FyreFontFetchResponse
}

/// Configuration for starting an embedded DevTools / MCP server in development builds.
public struct FyreDevToolsOptions: Sendable, Equatable {
    public var enabled: Bool
    public var host: String
    public var port: UInt16
    public var enableMCP: Bool
    public var mcpPort: UInt16

    public static let disabled = FyreDevToolsOptions(enabled: false)
    public static let standard = FyreDevToolsOptions()

    public init(
        enabled: Bool = true,
        host: String = "127.0.0.1",
        port: UInt16 = 9222,
        enableMCP: Bool = false,
        mcpPort: UInt16 = 0
    ) {
        self.enabled = enabled
        self.host = host
        self.port = port
        self.enableMCP = enableMCP
        self.mcpPort = mcpPort
    }
}

/// Active connection endpoints returned when a host starts its DevTools / MCP server.
public struct FyreDevToolsInfo: Sendable, Equatable {
    public let inspectorURL: URL?
    public let frontendURL: URL?
    public let mcpURL: URL?
    public let port: UInt16

    public init(
        inspectorURL: URL? = nil,
        frontendURL: URL? = nil,
        mcpURL: URL? = nil,
        port: UInt16 = 0
    ) {
        self.inspectorURL = inspectorURL
        self.frontendURL = frontendURL
        self.mcpURL = mcpURL
        self.port = port
    }
}

/// Receives asynchronous render, navigation, dialog, console, and font-face events from a ``FyreEngineHost``.
public protocol FyreHostDelegate: AnyObject, Sendable {
    func hostDidEmitCommit(_ commit: RenderCommit)
    func hostDidEmitNavigation(_ event: FyreNavigationEvent)
    func hostDidRequestDialog(_ request: FyreDialogRequest)
    func hostDidEmitConsole(level: FyreConsoleLevel, message: String)
    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String)
    func hostDidFailNavigation(tabID: FyreTabID, failure: FyreNavigationFailure)
    func hostDidChangeConnectionState(tabID: FyreTabID, state: FyreConnectionState)
    func hostDidDeclareFontFace(_ payload: FyreFontFacePayload)
}

public extension FyreHostDelegate {
    func hostDidDeclareFontFace(_ payload: FyreFontFacePayload) {}

    func hostDidChangeConnectionState(tabID: FyreTabID, state: FyreConnectionState) {}

    func hostDidFailNavigation(tabID: FyreTabID, failure: FyreNavigationFailure) {
        hostDidFailNavigation(tabID: tabID, url: failure.url, errorDescription: failure.message)
    }
}

/// Primary engine host abstraction bridging native UI sessions to either a real engine or mock host.
public protocol FyreEngineHost: AnyObject, Sendable {
    var delegate: (any FyreHostDelegate)? { get set }

    /// Optional host-supplied image resource fetcher (e.g. Crane's cookie-aware network stack).
    var imageResourceFetcher: (any FyreImageResourceFetcher)? { get }

    /// Optional host-supplied remote font fetcher (e.g. Crane's cookie-aware network stack + WOFF2 decoder).
    var fontResourceFetcher: (any FyreFontResourceFetcher)? { get }

    func start() async throws
    func shutdown() async

    /// Starts the host's DevTools / MCP server (if supported by the host) and returns its endpoints.
    func startDevTools(_ options: FyreDevToolsOptions) async throws -> FyreDevToolsInfo?

    /// Stops any active DevTools / MCP server cleanly before ``shutdown()``.
    func stopDevTools() async

    func createTab(initialURL: URL?, geometry: GeometrySnapshot) async throws -> FyreTabID
    func closeTab(_ tabID: FyreTabID) async

    func navigate(tabID: FyreTabID, url: URL) async
    func reload(tabID: FyreTabID) async
    func goBack(tabID: FyreTabID) async
    func goForward(tabID: FyreTabID) async
    func goHistory(tabID: FyreTabID, delta: Int) async
    func requestResync(tabID: FyreTabID) async

    func dispatchInput(tabID: FyreTabID, event: FyreInputEvent) async
    func respondToDialog(requestID: UInt64, response: FyreDialogResponse) async

    func notifyLayoutUpdated(tabID: FyreTabID) async
    func setVisibility(tabID: FyreTabID, visible: Bool) async
    func setViewport(tabID: FyreTabID, metrics: FyreViewportMetrics) async
    func setCSSEnv(tabID: FyreTabID, env: FyreCSSEnv) async
    func setPreferences(_ preferences: FyreUserPreferences) async
    /// Updates the client's live platform/environment profile serialized into the
    /// HTTP `Accept: text/swiftui+vml; ...` header for subsequent requests and runtime sync.
    func setClientProfile(_ profile: FyreClientProfile) async
    /// Reports device network reachability updates to the engine
    /// (forwarded by Crane to `navigator.onLine` and `window` `online`/`offline` events).
    func setNetworkReachability(_ reachability: FyreReachabilityState) async
    /// Publishes the native renderer's dialect capability manifest for O(1) local
    /// VSS `@supports (...)` evaluation and memoized signature probes (VSS 1.0 §9.3).
    func setDialectCapabilities(_ capabilities: FyreDialectCapabilities) async
    func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async
    func flushStorage() async

    func registerCapability(_ provider: any FyreCapabilityProvider) async
    func unregisterCapability(id: String) async
}

public extension FyreEngineHost {
    var imageResourceFetcher: (any FyreImageResourceFetcher)? { nil }
    var fontResourceFetcher: (any FyreFontResourceFetcher)? { nil }

    func startDevTools(_ options: FyreDevToolsOptions) async throws -> FyreDevToolsInfo? { nil }

    func stopDevTools() async {}

    func setClientProfile(_ profile: FyreClientProfile) async {}

    func setNetworkReachability(_ reachability: FyreReachabilityState) async {}

    func setDialectCapabilities(_ capabilities: FyreDialectCapabilities) async {}

    /// Traverses session history by `delta` steps (negative for back, positive for forward).
    ///
    /// Hosts that support atomic multi-step traversal should override this method.
    /// The default step-by-step fallback caps traversal at 1,024 steps and stops early
    /// if the current task is cancelled.
    func goHistory(tabID: FyreTabID, delta: Int) async {
        guard delta != 0 else { return }
        let maxSteps: UInt = 1_024
        let steps = Int(min(delta.magnitude, maxSteps))
        if delta < 0 {
            for _ in 0..<steps {
                if Task.isCancelled { break }
                await goBack(tabID: tabID)
            }
        } else {
            for _ in 0..<steps {
                if Task.isCancelled { break }
                await goForward(tabID: tabID)
            }
        }
    }
}

import Foundation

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

/// Receives asynchronous render, navigation, dialog, and console events from a ``FyreEngineHost``.
public protocol FyreHostDelegate: AnyObject, Sendable {
    func hostDidEmitCommit(_ commit: RenderCommit)
    func hostDidEmitNavigation(_ event: FyreNavigationEvent)
    func hostDidRequestDialog(_ request: FyreDialogRequest)
    func hostDidEmitConsole(level: FyreConsoleLevel, message: String)
    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String)
}

/// Primary engine host abstraction bridging native UI sessions to either a real engine or mock host.
public protocol FyreEngineHost: AnyObject, Sendable {
    var delegate: (any FyreHostDelegate)? { get set }

    func start() async throws
    func shutdown() async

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
    func notifyMemoryPressure(_ level: FyreMemoryPressureLevel) async
    func flushStorage() async

    func registerCapability(_ provider: any FyreCapabilityProvider) async
    func unregisterCapability(id: String) async
}

public extension FyreEngineHost {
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

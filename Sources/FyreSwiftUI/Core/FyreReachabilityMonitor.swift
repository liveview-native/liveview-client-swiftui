import Dispatch
import Foundation
import Network
import Observation
import os
import SwiftUI
import Synchronization

/// Primary active network interface reported by ``FyreReachabilityMonitor``.
public enum FyreNetworkInterfaceKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case wifi
    case cellular
    case wiredEthernet
    case loopback
    case other
    case none
}

/// Immutable point-in-time snapshot of network reachability characteristics.
public struct FyreReachabilitySnapshot: Sendable, Equatable, Hashable {
    public let isConnected: Bool
    public let isExpensive: Bool
    public let isConstrained: Bool
    public let interfaceKind: FyreNetworkInterfaceKind

    public init(
        isConnected: Bool,
        isExpensive: Bool = false,
        isConstrained: Bool = false,
        interfaceKind: FyreNetworkInterfaceKind = .other
    ) {
        self.isConnected = isConnected
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.interfaceKind = isConnected ? interfaceKind : .none
    }

    /// Convenience offline snapshot (`isConnected == false`, `interfaceKind == .none`).
    public static let offline = FyreReachabilitySnapshot(
        isConnected: false,
        isExpensive: false,
        isConstrained: false,
        interfaceKind: .none
    )

    /// Convenience connected snapshot.
    public static func connected(
        interfaceKind: FyreNetworkInterfaceKind = .wifi,
        isExpensive: Bool = false,
        isConstrained: Bool = false
    ) -> FyreReachabilitySnapshot {
        FyreReachabilitySnapshot(
            isConnected: true,
            isExpensive: isExpensive,
            isConstrained: isConstrained,
            interfaceKind: interfaceKind
        )
    }
}

/// Abstraction over live OS path monitoring (`Network.NWPathMonitor`) so unit tests
/// can inject deterministic offline/online transitions without relying on live network changes.
public protocol FyreReachabilityProviding: AnyObject, Sendable {
    /// Begins monitoring network reachability and invokes `onUpdate` whenever status changes.
    func start(onUpdate: @escaping @Sendable (FyreReachabilitySnapshot) -> Void)

    /// Stops monitoring and releases any underlying system monitor resources.
    func stop()
}

/// Default Apple `Network.NWPathMonitor`-backed reachability provider.
///
/// Works across macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, and visionOS 2+ with zero
/// third-party dependencies. Each ``start(onUpdate:)`` creates a fresh `NWPathMonitor`
/// instance so stop/restart cycles behave deterministically.
public final class FyreNWPathReachabilityProvider: FyreReachabilityProviding, Sendable {
    private struct Storage: @unchecked Sendable {
        var monitor: NWPathMonitor?
    }

    private let storage = Mutex(Storage())
    private let queue: DispatchQueue

    public init(queueLabel: String = "dev.fyre.swiftui.reachability") {
        self.queue = DispatchQueue(label: queueLabel, qos: .utility)
    }

    deinit {
        let monitorToCancel = storage.withLock { state -> NWPathMonitor? in
            let current = state.monitor
            state.monitor = nil
            return current
        }
        monitorToCancel?.pathUpdateHandler = nil
        monitorToCancel?.cancel()
    }

    public func start(onUpdate: @escaping @Sendable (FyreReachabilitySnapshot) -> Void) {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            onUpdate(Self.snapshot(from: path))
        }

        let previous = storage.withLock { state -> NWPathMonitor? in
            let old = state.monitor
            state.monitor = monitor
            return old
        }
        previous?.pathUpdateHandler = nil
        previous?.cancel()

        monitor.start(queue: queue)
    }

    public func stop() {
        let monitorToCancel = storage.withLock { state -> NWPathMonitor? in
            let current = state.monitor
            state.monitor = nil
            return current
        }
        monitorToCancel?.pathUpdateHandler = nil
        monitorToCancel?.cancel()
    }

    static func snapshot(from path: NWPath) -> FyreReachabilitySnapshot {
        let isConnected = path.status == .satisfied
        let interfaceKind: FyreNetworkInterfaceKind
        if !isConnected {
            interfaceKind = .none
        } else if path.usesInterfaceType(.wifi) {
            interfaceKind = .wifi
        } else if path.usesInterfaceType(.cellular) {
            interfaceKind = .cellular
        } else if path.usesInterfaceType(.wiredEthernet) {
            interfaceKind = .wiredEthernet
        } else if path.usesInterfaceType(.loopback) {
            interfaceKind = .loopback
        } else if path.usesInterfaceType(.other) {
            interfaceKind = .other
        } else {
            interfaceKind = .none
        }

        return FyreReachabilitySnapshot(
            isConnected: isConnected,
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained,
            interfaceKind: interfaceKind
        )
    }
}

/// Thread-safe, `@Observable`, `@MainActor` network reachability monitor backed by
/// Apple's `Network.NWPathMonitor` (or an injected ``FyreReachabilityProviding`` test double).
///
/// Monitoring starts lazily when ``start()`` is invoked (or when mounted in ``FyreView`` /
/// ``FyreOfflineBannerView``), stops deterministically in ``stop()`` and `deinit`, and fires
/// ``onReconnect`` (and increments ``reconnectRevision``) **only** when transitioning from
/// `isConnected == false` to `isConnected == true`.
@Observable
@MainActor
public final class FyreReachabilityMonitor {
    private struct ProviderState: Sendable {
        var provider: any FyreReachabilityProviding
        var isStarted: Bool = false
        var generation: UInt64 = 0
        var pendingSnapshots: [FyreReachabilitySnapshot] = []
        var drainScheduled: Bool = false
    }

    /// Whether the device currently has a satisfied network path.
    public private(set) var isConnected: Bool

    /// Whether the active path is considered expensive (e.g., cellular or personal hotspot).
    public private(set) var isExpensive: Bool

    /// Whether Low Data Mode or another path constraint is active.
    public private(set) var isConstrained: Bool

    /// Primary active network interface type, or `.none` while offline.
    public private(set) var interfaceKind: FyreNetworkInterfaceKind

    /// Whether the underlying reachability provider is currently active.
    public private(set) var isMonitoring: Bool = false

    /// Monotonically incremented exclusively on `isConnected: false -> true` transitions
    /// so multiple SwiftUI views can react to reconnection without overwriting ``onReconnect``.
    public private(set) var reconnectRevision: UInt64 = 0

    /// Optional callback invoked on `@MainActor` ONLY when transitioning from
    /// `isConnected == false` to `isConnected == true`.
    @ObservationIgnored
    public var onReconnect: (@MainActor () -> Void)?

    /// Optional manual status override for previews, diagnostics, and deterministic testing.
    ///
    /// While non-nil, live provider updates are stored internally without mutating published
    /// state; setting or clearing `statusOverride` applies the effective transition immediately
    /// (including firing ``onReconnect`` on `false -> true`).
    @ObservationIgnored
    public var statusOverride: FyreReachabilitySnapshot? {
        didSet {
            if let overrideSnapshot = statusOverride {
                applyEffectiveSnapshot(overrideSnapshot)
            } else {
                applyEffectiveSnapshot(latestProviderSnapshot)
            }
        }
    }

    @ObservationIgnored
    private let providerState: Mutex<ProviderState>

    @ObservationIgnored
    private var latestProviderSnapshot: FyreReachabilitySnapshot

    @ObservationIgnored
    private var reconnectObservers: [UUID: @MainActor () -> Void] = [:]

    /// Creates a lazy reachability monitor using `provider` (defaults to `NWPathMonitor`).
    ///
    /// Pass `startImmediately: true` to begin monitoring immediately; otherwise call ``start()``
    /// (or attach the monitor to ``FyreView`` / ``FyreOfflineBannerView``, which starts it lazily).
    public init(
        provider: any FyreReachabilityProviding = FyreNWPathReachabilityProvider(),
        initialSnapshot: FyreReachabilitySnapshot = FyreReachabilitySnapshot(
            isConnected: true,
            isExpensive: false,
            isConstrained: false,
            interfaceKind: .other
        ),
        startImmediately: Bool = false
    ) {
        self.isConnected = initialSnapshot.isConnected
        self.isExpensive = initialSnapshot.isExpensive
        self.isConstrained = initialSnapshot.isConstrained
        self.interfaceKind = initialSnapshot.interfaceKind
        self.latestProviderSnapshot = initialSnapshot
        self.providerState = Mutex(ProviderState(provider: provider))

        if startImmediately {
            start()
        }
    }

    deinit {
        let providerToStop: (any FyreReachabilityProviding)? = providerState.withLock { state in
            let wasStarted = state.isStarted
            state.isStarted = false
            state.generation &+= 1
            state.pendingSnapshots.removeAll(keepingCapacity: false)
            state.drainScheduled = false
            return wasStarted ? state.provider : nil
        }
        providerToStop?.stop()
    }

    /// Current published snapshot reflecting either ``statusOverride`` or the latest provider state.
    public var currentSnapshot: FyreReachabilitySnapshot {
        FyreReachabilitySnapshot(
            isConnected: isConnected,
            isExpensive: isExpensive,
            isConstrained: isConstrained,
            interfaceKind: interfaceKind
        )
    }

    /// Starts monitoring network reachability if not already started. Safe to call repeatedly.
    public func start() {
        let startInfo: (provider: any FyreReachabilityProviding, generation: UInt64)? = providerState.withLock { state in
            guard !state.isStarted else { return nil }
            state.isStarted = true
            state.generation &+= 1
            state.pendingSnapshots.removeAll(keepingCapacity: true)
            state.drainScheduled = false
            return (state.provider, state.generation)
        }
        guard let startInfo else { return }

        isMonitoring = true
        let expectedGeneration = startInfo.generation
        startInfo.provider.start { [weak self] snapshot in
            self?.enqueueProviderSnapshot(snapshot, generation: expectedGeneration)
        }
    }

    /// Alias for ``start()`` communicating lazy start intent.
    public func startIfNeeded() {
        start()
    }

    /// Stops monitoring deterministically and discards any pending queued updates.
    public func stop() {
        let providerToStop: (any FyreReachabilityProviding)? = providerState.withLock { state in
            let wasStarted = state.isStarted
            state.isStarted = false
            state.generation &+= 1
            state.pendingSnapshots.removeAll(keepingCapacity: false)
            state.drainScheduled = false
            return wasStarted ? state.provider : nil
        }
        if isMonitoring {
            isMonitoring = false
        }
        providerToStop?.stop()
    }

    /// Registers an additional observer invoked alongside ``onReconnect`` on `false -> true` transitions.
    @discardableResult
    public func addReconnectObserver(_ observer: @escaping @MainActor () -> Void) -> UUID {
        let token = UUID()
        reconnectObservers[token] = observer
        return token
    }

    /// Removes a previously registered reconnect observer.
    public func removeReconnectObserver(_ token: UUID) {
        reconnectObservers.removeValue(forKey: token)
    }

    // MARK: - Thread-Safe FIFO Provider Delivery

    private nonisolated func enqueueProviderSnapshot(
        _ snapshot: FyreReachabilitySnapshot,
        generation expectedGeneration: UInt64
    ) {
        let shouldScheduleDrain = providerState.withLock { state -> Bool in
            guard state.isStarted, state.generation == expectedGeneration else {
                return false
            }
            state.pendingSnapshots.append(snapshot)
            if !state.drainScheduled {
                state.drainScheduled = true
                return true
            }
            return false
        }

        guard shouldScheduleDrain else { return }
        Task { @MainActor [weak self] in
            self?.drainPendingSnapshots()
        }
    }

    private func drainPendingSnapshots() {
        while true {
            let batch = providerState.withLock { state -> [FyreReachabilitySnapshot] in
                guard state.isStarted, !state.pendingSnapshots.isEmpty else {
                    state.pendingSnapshots.removeAll(keepingCapacity: true)
                    state.drainScheduled = false
                    return []
                }
                let next = state.pendingSnapshots
                state.pendingSnapshots.removeAll(keepingCapacity: true)
                return next
            }

            if batch.isEmpty {
                break
            }

            for snapshot in batch {
                latestProviderSnapshot = snapshot
                if statusOverride == nil {
                    applyEffectiveSnapshot(snapshot)
                }
            }
        }
    }

    private func applyEffectiveSnapshot(_ snapshot: FyreReachabilitySnapshot) {
        let wasConnected = isConnected

        if isConnected != snapshot.isConnected {
            isConnected = snapshot.isConnected
        }
        if isExpensive != snapshot.isExpensive {
            isExpensive = snapshot.isExpensive
        }
        if isConstrained != snapshot.isConstrained {
            isConstrained = snapshot.isConstrained
        }
        if interfaceKind != snapshot.interfaceKind {
            interfaceKind = snapshot.interfaceKind
        }

        if wasConnected != snapshot.isConnected {
            if snapshot.isConnected {
                FyreLoggers.network.info(
                    "Network reachability restored via \(snapshot.interfaceKind.rawValue, privacy: .public)"
                )
            } else {
                FyreLoggers.network.warning("Network reachability lost (offline)")
            }
        }

        // Notify reconnect callbacks ONLY on offline (false) -> online (true) transitions.
        if !wasConnected && snapshot.isConnected {
            reconnectRevision &+= 1
            onReconnect?()
            let tokens = Array(reconnectObservers.keys)
            for token in tokens {
                reconnectObservers[token]?()
            }
        }
    }
}

// MARK: - SwiftUI Environment Integration

extension EnvironmentValues {
    /// Optional network reachability monitor injected into the SwiftUI environment
    /// for non-blocking offline banners and automatic reconnect retries in ``FyreView``.
    ///
    /// Defaults to `nil` (non-trapping) with zero overhead when not configured.
    @Entry public var fyreReachabilityMonitor: FyreReachabilityMonitor? = nil
}

extension View {
    /// Injects a ``FyreReachabilityMonitor`` into the SwiftUI environment so descendant
    /// ``FyreView`` instances automatically display offline UX and retry on reconnect.
    public func fyreReachabilityMonitor(_ monitor: FyreReachabilityMonitor?) -> some View {
        environment(\.fyreReachabilityMonitor, monitor)
    }
}

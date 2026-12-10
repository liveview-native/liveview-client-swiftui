import Foundation
import Observation
import os
import Synchronization
import FyreBridge

/// Coordinates a ``FyreEngineHost``, ``FyreElementRegistry``, ``ModifierParser``,
/// and all active ``FyreTabSession`` instances.
@Observable
@MainActor
public final class FyreEngine {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "Engine")
    private static let consoleLogger = Logger(subsystem: "FyreSwiftUI", category: "Console")

    /// The underlying engine host (real Crane engine or mock host).
    public let host: any FyreEngineHost

    /// Registry of exact case-sensitive SwiftUI views, modifiers, native functions, and capabilities.
    public let registry: FyreElementRegistry

    /// Shared parser for `style="..."` SwiftUI modifier chains backed by ``registry``.
    public let modifierParser: ModifierParser

    /// Whether ``start()`` has successfully started the engine host.
    public private(set) var isStarted: Bool = false

    @ObservationIgnored
    private var sessions: [FyreTabID: FyreTabSession] = [:]

    @ObservationIgnored
    private var inFlightOpenTabs: Int = 0

    @ObservationIgnored
    private var pendingEventsByTab: [FyreTabID: [FyreHostQueuedEvent]] = [:]

    @ObservationIgnored
    private var isDrainingEvents: Bool = false

    @ObservationIgnored
    private var delegateBridge: FyreHostDelegateBridge?

    public init(
        host: any FyreEngineHost,
        registry: FyreElementRegistry = .standard()
    ) {
        self.host = host
        self.registry = registry
        self.modifierParser = ModifierParser(registry: registry)

        let bridge = FyreHostDelegateBridge(engine: self)
        self.delegateBridge = bridge
        self.host.delegate = bridge
    }

    // MARK: - Lifecycle

    /// Starts the engine host and registers all capabilities from ``registry``.
    ///
    /// Safe to call multiple times; subsequent calls after startup are no-ops.
    public func start() async throws {
        if isStarted {
            return
        }

        if host.delegate == nil, let delegateBridge {
            host.delegate = delegateBridge
        }

        try await host.start()

        for capability in registry.allCapabilities {
            await host.registerCapability(capability)
        }

        isStarted = true
    }

    /// Opens a new tab on the host and creates a corresponding ``FyreTabSession``.
    ///
    /// Automatically calls ``start()`` if the engine has not yet been started.
    /// Any commits or navigation events emitted during `host.createTab` are
    /// buffered and drained synchronously into the new session before returning.
    public func openTab(url: URL? = nil) async throws -> FyreTabSession {
        if !isStarted {
            try await start()
        }

        inFlightOpenTabs += 1
        defer {
            inFlightOpenTabs -= 1
            if inFlightOpenTabs == 0 {
                pendingEventsByTab.removeAll()
            }
        }

        let geometry = GeometrySnapshot()
        let tabID = try await host.createTab(initialURL: url, geometry: geometry)

        let session = FyreTabSession(id: tabID, engine: self, geometry: geometry)
        sessions[tabID] = session

        if let bufferedEvents = pendingEventsByTab.removeValue(forKey: tabID) {
            for event in bufferedEvents {
                deliver(event, to: session)
            }
        }

        drainHostEvents()
        return session
    }

    /// Closes a single tab session and removes it from tracking.
    public func closeTab(_ session: FyreTabSession) async {
        sessions.removeValue(forKey: session.id)
        pendingEventsByTab.removeValue(forKey: session.id)
        await host.closeTab(session.id)
    }

    /// Deterministically tears down the engine: closes all open tabs first,
    /// clears parser caches, and shuts down the underlying host.
    public func shutdown() async {
        let openSessions = Array(sessions.values)
        sessions.removeAll()
        pendingEventsByTab.removeAll()

        for session in openSessions {
            await host.closeTab(session.id)
        }

        modifierParser.clearCache()
        await host.shutdown()
        isStarted = false
    }

    // MARK: - Environment & Memory Pressure

    /// Synchronizes user appearance and accessibility preferences with the host.
    public func setPreferences(_ preferences: FyreUserPreferences) {
        let host = self.host
        Task {
            await host.setPreferences(preferences)
        }
    }

    /// Responds to system memory pressure by clearing modifier caches, evicting
    /// all frozen navigation snapshots, and notifying the underlying engine host.
    public func handleMemoryPressure(_ level: FyreMemoryPressureLevel) {
        modifierParser.clearCache()
        for session in sessions.values {
            session.navigation.evictAllSnapshots()
        }

        let host = self.host
        Task {
            await host.notifyMemoryPressure(level)
        }
    }

    /// Returns the active ``FyreTabSession`` for `tabID`, if still open.
    public func session(for tabID: FyreTabID) -> FyreTabSession? {
        sessions[tabID]
    }

    // MARK: - Host Event Delivery (Strict FIFO on MainActor)

    fileprivate func drainHostEvents() {
        guard !isDrainingEvents, let bridge = delegateBridge else { return }
        isDrainingEvents = true
        defer { isDrainingEvents = false }

        while true {
            let batch = bridge.takePendingBatch()
            if batch.isEmpty {
                break
            }
            for event in batch {
                handleHostEvent(event)
            }
        }
    }

    private func handleHostEvent(_ event: FyreHostQueuedEvent) {
        switch event {
        case .commit(let commit):
            routeTabEvent(event, tabID: commit.tabID)

        case .navigation(let navEvent):
            routeTabEvent(event, tabID: navEvent.tabID)

        case .dialog(let request):
            routeTabEvent(event, tabID: request.tabID)

        case .navigationFailure(let tabID, _, _):
            routeTabEvent(event, tabID: tabID)

        case .console(let level, let message):
            logConsoleMessage(level: level, message: message)
        }
    }

    private func routeTabEvent(_ event: FyreHostQueuedEvent, tabID: FyreTabID) {
        if let session = sessions[tabID] {
            deliver(event, to: session)
        } else if inFlightOpenTabs > 0 {
            pendingEventsByTab[tabID, default: []].append(event)
        } else {
            Self.logger.debug("Ignoring host event for unknown or closed tab \(tabID)")
        }
    }

    private func deliver(_ event: FyreHostQueuedEvent, to session: FyreTabSession) {
        switch event {
        case .commit(let commit):
            session.receiveCommit(commit)
        case .navigation(let navEvent):
            session.receiveNavigation(navEvent)
        case .dialog(let request):
            session.receiveDialog(request)
        case .navigationFailure(_, let url, let errorDescription):
            session.receiveNavigationFailure(url: url, errorDescription: errorDescription)
        case .console:
            break
        }
    }

    private func logConsoleMessage(level: FyreConsoleLevel, message: String) {
        switch level {
        case .debug:
            Self.consoleLogger.debug("\(message, privacy: .public)")
        case .log, .info:
            Self.consoleLogger.info("\(message, privacy: .public)")
        case .warning:
            Self.consoleLogger.warning("\(message, privacy: .public)")
        case .error:
            Self.consoleLogger.error("\(message, privacy: .public)")
        }
    }
}

// MARK: - Non-Retaining Sendable Delegate Bridge

private enum FyreHostQueuedEvent: Sendable {
    case commit(RenderCommit)
    case navigation(FyreNavigationEvent)
    case dialog(FyreDialogRequest)
    case console(level: FyreConsoleLevel, message: String)
    case navigationFailure(tabID: FyreTabID, url: URL, errorDescription: String)
}

private struct WeakFyreEngineBox: @unchecked Sendable {
    weak var value: FyreEngine?
}

private final class FyreHostDelegateBridge: FyreHostDelegate, Sendable {
    private struct QueueState: Sendable {
        var events: [FyreHostQueuedEvent] = []
        var drainScheduled: Bool = false
    }

    private let queue: Mutex<QueueState>
    private let engineRef: WeakFyreEngineBox

    init(engine: FyreEngine) {
        self.queue = Mutex(QueueState())
        self.engineRef = WeakFyreEngineBox(value: engine)
    }

    func hostDidEmitCommit(_ commit: RenderCommit) {
        enqueue(.commit(commit))
    }

    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
        enqueue(.navigation(event))
    }

    func hostDidRequestDialog(_ request: FyreDialogRequest) {
        enqueue(.dialog(request))
    }

    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {
        enqueue(.console(level: level, message: message))
    }

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        enqueue(.navigationFailure(tabID: tabID, url: url, errorDescription: errorDescription))
    }

    func takePendingBatch() -> [FyreHostQueuedEvent] {
        queue.withLock { state in
            if state.events.isEmpty {
                state.drainScheduled = false
                return []
            }
            let batch = state.events
            state.events.removeAll(keepingCapacity: true)
            return batch
        }
    }

    private func enqueue(_ event: FyreHostQueuedEvent) {
        let shouldSchedule = queue.withLock { state -> Bool in
            state.events.append(event)
            if state.drainScheduled {
                return false
            }
            state.drainScheduled = true
            return true
        }

        if shouldSchedule {
            let engineRef = self.engineRef
            Task { @MainActor in
                engineRef.value?.drainHostEvents()
            }
        }
    }
}

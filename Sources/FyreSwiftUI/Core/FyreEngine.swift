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

    private struct WeakSessionBox {
        weak var value: FyreTabSession?
    }

    /// The underlying engine host (real Crane engine or mock host).
    public let host: any FyreEngineHost

    /// Registry of exact case-sensitive SwiftUI views, modifiers, native functions, and capabilities.
    public let registry: FyreElementRegistry

    /// Shared parser for `style="..."` SwiftUI modifier chains backed by ``registry``.
    public let modifierParser: ModifierParser

    /// Whether ``start()`` has successfully started the engine host.
    public private(set) var isStarted: Bool = false

    @ObservationIgnored
    private var sessions: [FyreTabID: WeakSessionBox] = [:]

    @ObservationIgnored
    private var inFlightOpenTabs: Int = 0

    @ObservationIgnored
    private var pendingEventsByTab: [FyreTabID: [FyreHostQueuedEvent]] = [:]

    @ObservationIgnored
    private var isDrainingEvents: Bool = false

    @ObservationIgnored
    private var startTask: Task<Void, Error>?

    @ObservationIgnored
    private var shutdownEpoch: UInt64 = 0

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
    /// Safe to call multiple times or concurrently; concurrent callers coalesce onto
    /// a single startup task, and subsequent calls after startup are no-ops.
    public func start() async throws {
        if isStarted {
            return
        }

        if let existingTask = startTask {
            try await existingTask.value
            return
        }

        let epoch = shutdownEpoch
        let task = Task { @MainActor [weak self] in
            guard let self else {
                throw CancellationError()
            }

            if self.host.delegate == nil, let delegateBridge = self.delegateBridge {
                self.host.delegate = delegateBridge
            }

            try await self.host.start()

            try Task.checkCancellation()
            guard self.shutdownEpoch == epoch else {
                throw CancellationError()
            }

            for capability in self.registry.allCapabilities {
                try Task.checkCancellation()
                guard self.shutdownEpoch == epoch else {
                    throw CancellationError()
                }
                await self.host.registerCapability(capability)
            }

            try Task.checkCancellation()
            guard self.shutdownEpoch == epoch else {
                throw CancellationError()
            }

            self.isStarted = true
        }

        startTask = task
        defer {
            if startTask == task {
                startTask = nil
            }
        }
        try await task.value
    }

    /// Opens a new tab on the host and creates a corresponding ``FyreTabSession``.
    ///
    /// Automatically calls ``start()`` if the engine has not yet been started.
    /// Any commits or navigation events emitted during `host.createTab` are
    /// buffered and drained synchronously into the new session before returning.
    /// If the calling task is cancelled or ``shutdown()`` runs while `host.createTab`
    /// is in flight, the newly created tab is closed immediately and `CancellationError` is thrown.
    public func openTab(url: URL? = nil) async throws -> FyreTabSession {
        pruneDeadSessions()
        let epoch = shutdownEpoch

        if !isStarted {
            try await start()
        }

        if Task.isCancelled || shutdownEpoch != epoch {
            throw CancellationError()
        }

        inFlightOpenTabs += 1
        defer {
            inFlightOpenTabs -= 1
            if inFlightOpenTabs == 0 {
                pendingEventsByTab.removeAll()
            }
        }

        let geometry = GeometrySnapshot()
        let tabID: FyreTabID
        do {
            tabID = try await host.createTab(initialURL: url, geometry: geometry)
        } catch {
            if Task.isCancelled || shutdownEpoch != epoch {
                throw CancellationError()
            }
            throw error
        }

        if Task.isCancelled || shutdownEpoch != epoch {
            pendingEventsByTab.removeValue(forKey: tabID)
            await host.closeTab(tabID)
            throw CancellationError()
        }

        let session = FyreTabSession(id: tabID, engine: self, geometry: geometry)
        sessions[tabID] = WeakSessionBox(value: session)

        if let bufferedEvents = pendingEventsByTab.removeValue(forKey: tabID) {
            for event in bufferedEvents {
                deliver(event, to: session)
            }
        }

        drainHostEvents()
        return session
    }

    /// Closes a single tab session, invalidates its pump/dialogs/watchdogs,
    /// and removes it from tracking if it is still the active session for its tab ID.
    public func closeTab(_ session: FyreTabSession) async {
        pruneDeadSessions()
        guard let box = sessions[session.id], box.value === session else {
            session.invalidate()
            return
        }
        sessions.removeValue(forKey: session.id)
        pendingEventsByTab.removeValue(forKey: session.id)
        session.invalidate()
        await host.closeTab(session.id)
    }

    /// Deterministically tears down the engine: invalidates and closes all live tabs,
    /// discards pending host events, clears parser caches, and shuts down the underlying host.
    public func shutdown() async {
        shutdownEpoch &+= 1
        startTask?.cancel()
        startTask = nil

        let openSessions = sessions.values.compactMap(\.value)
        sessions.removeAll()
        pendingEventsByTab.removeAll()
        delegateBridge?.discardPendingEvents()

        for session in openSessions {
            session.invalidate()
        }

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
    /// all frozen navigation snapshots, shrinking node stores, and notifying the host.
    public func handleMemoryPressure(_ level: FyreMemoryPressureLevel) {
        modifierParser.clearCache()
        pruneDeadSessions()
        for box in sessions.values {
            box.value?.handleMemoryPressure()
        }

        let host = self.host
        Task {
            await host.notifyMemoryPressure(level)
        }
    }

    /// Returns the active ``FyreTabSession`` for `tabID`, if still alive and open.
    public func session(for tabID: FyreTabID) -> FyreTabSession? {
        guard let box = sessions[tabID] else { return nil }
        guard let live = box.value else {
            sessions.removeValue(forKey: tabID)
            return nil
        }
        return live
    }

    private func pruneDeadSessions() {
        let deadIDs = sessions.compactMap { id, box in
            box.value == nil ? id : nil
        }
        for id in deadIDs {
            sessions.removeValue(forKey: id)
        }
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
        if let box = sessions[tabID] {
            if let session = box.value {
                deliver(event, to: session)
                return
            } else {
                sessions.removeValue(forKey: tabID)
            }
        }

        if inFlightOpenTabs > 0 {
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

    func discardPendingEvents() {
        queue.withLock { state in
            state.events.removeAll(keepingCapacity: false)
            state.drainScheduled = false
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

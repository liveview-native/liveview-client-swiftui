import Foundation
import Observation
import os
import Synchronization
import FyreBridge

/// A non-blocking diagnostic message surfaced for debugging in development builds.
public struct FyreDebugDiagnostic: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let severity: FyreDiagnosticSeverity
    public let code: String?
    public let category: String
    public let message: String
    public let hint: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        severity: FyreDiagnosticSeverity = .warning,
        code: String? = nil,
        category: String,
        message: String,
        hint: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.severity = severity
        self.code = code
        self.category = category
        self.message = message
        self.hint = hint
    }
}

/// Manages the reactive document store, layout geometry, navigation coordinator,
/// modal dialogs, and strictly serialized non-blocking event dispatch for a single browser tab.
@Observable
@MainActor
public final class FyreTabSession: Identifiable {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "TabSession")
    private static let maxDiagnostics = 20

    private struct LifecycleState: Sendable {
        var isInvalidated: Bool = false
        var watchdogTasks: [String: Task<Void, Never>] = [:]
    }

    public let id: FyreTabID
    public let engine: FyreEngine
    public let store: FyreNodeStore
    public let geometry: GeometrySnapshot
    public let navigation: NavigationCoordinator

    /// Currently active modal dialog requested by the engine, if any.
    public var activeDialog: FyreDialogRequest?

    /// Bounded ring of recent diagnostic messages (capped at 20 entries).
    public var debugDiagnostics: [FyreDebugDiagnostic] = []

    /// Description of the most recent navigation failure, cleared on successful navigation.
    public var lastNavigationError: String?

    /// URL of the most recent failed navigation, used by Retry actions and cleared on success.
    public private(set) var lastFailedNavigationURL: URL?

    /// Whether at least one `NavigationStack` destination view is currently mounted for this session.
    public private(set) var hasMountedDestination: Bool = false

    @ObservationIgnored
    private let hostRef: any FyreEngineHost

    @ObservationIgnored
    private let lifecycleLock: Mutex<LifecycleState>

    @ObservationIgnored
    private let outboundContinuation: AsyncStream<@Sendable () async -> Void>.Continuation

    @ObservationIgnored
    private let outboundPumpTask: Task<Void, Never>

    @ObservationIgnored
    private var pendingDialogs: [FyreDialogRequest] = []

    @ObservationIgnored
    private var layoutUpdatePending: Bool = false

    @ObservationIgnored
    private var pendingOutgoingSnapshot: (key: String, snapshot: FyreNodeSnapshot)?

    /// Watchdog delay before flagging a SwiftUI sheet or pop transition that never materialized.
    @ObservationIgnored
    public var presentationWatchdogDelay: Duration = .milliseconds(750)

    @ObservationIgnored
    private var isMountedInFyreView: Bool = false

    @ObservationIgnored
    private var mountedModalIDs: Set<String> = []

    @ObservationIgnored
    private var mountedDestinationIDs: Set<String> = []

    /// Number of dialogs currently queued behind ``activeDialog``.
    public var pendingDialogCount: Int {
        pendingDialogs.count
    }

    public init(
        id: FyreTabID,
        engine: FyreEngine,
        geometry: GeometrySnapshot = GeometrySnapshot()
    ) {
        self.id = id
        self.engine = engine
        self.hostRef = engine.host
        self.geometry = geometry
        self.store = FyreNodeStore(geometry: geometry)
        self.navigation = NavigationCoordinator()
        self.lifecycleLock = Mutex(LifecycleState())

        let (stream, continuation) = AsyncStream<@Sendable () async -> Void>.makeStream()
        self.outboundContinuation = continuation
        self.outboundPumpTask = Task {
            for await operation in stream {
                if Task.isCancelled { break }
                await operation()
            }
        }

        self.navigation.onUserPop = { [weak self] popCount in
            guard let self, popCount > 0 else { return }
            if popCount == 1 {
                self.goBack()
            } else {
                self.goHistory(delta: -popCount)
            }
        }
        self.navigation.onUserDismissSheet = { [weak self] in
            self?.goBack()
        }
        self.navigation.onUserDismissFullScreenCover = { [weak self] in
            self?.goBack()
        }
    }

    deinit {
        outboundContinuation.finish()
        let (wasInvalidated, tasks) = lifecycleLock.withLock { state -> (Bool, [Task<Void, Never>]) in
            let prev = state.isInvalidated
            state.isInvalidated = true
            let all = Array(state.watchdogTasks.values)
            state.watchdogTasks.removeAll()
            return (prev, all)
        }
        for task in tasks {
            task.cancel()
        }
        if !wasInvalidated {
            let host = hostRef
            let tabID = id
            Task {
                await host.closeTab(tabID)
            }
        }
    }

    // MARK: - Lifecycle & Memory Pressure

    /// Cancels watchdogs, dismisses active/queued dialogs, and finishes the outbound FIFO pump.
    func invalidate() {
        let alreadyInvalidated = lifecycleLock.withLock { state -> Bool in
            if state.isInvalidated { return true }
            state.isInvalidated = true
            return false
        }
        guard !alreadyInvalidated else { return }

        cancelAllWatchdogs()
        pendingOutgoingSnapshot = nil
        layoutUpdatePending = false
        isMountedInFyreView = false
        mountedModalIDs.removeAll()
        mountedDestinationIDs.removeAll()
        if hasMountedDestination {
            hasMountedDestination = false
        }

        var dialogsToDismiss: [FyreDialogRequest] = []
        if let active = activeDialog {
            dialogsToDismiss.append(active)
            activeDialog = nil
        }
        if !pendingDialogs.isEmpty {
            dialogsToDismiss.append(contentsOf: pendingDialogs)
            pendingDialogs.removeAll()
        }

        if !dialogsToDismiss.isEmpty {
            let host = engine.host
            for request in dialogsToDismiss {
                let requestID = request.id
                outboundContinuation.yield {
                    await host.respondToDialog(requestID: requestID, response: .dismissed)
                }
            }
        }

        outboundContinuation.finish()
    }

    func handleMemoryPressure() {
        pendingOutgoingSnapshot = nil
        navigation.evictAllSnapshots()
        store.shrinkIfNeeded()
    }

    private var isInvalidated: Bool {
        lifecycleLock.withLock { $0.isInvalidated }
    }

    // MARK: - Engine-Inbound Handlers

    func receiveCommit(_ commit: RenderCommit) {
        guard !isInvalidated else { return }

        let startsWithReset: Bool
        if case .resetDocument = commit.ops.first {
            startsWithReset = true
        } else {
            startsWithReset = false
        }

        let isStaleReset = startsWithReset
            && store.lastSequence > 0
            && commit.sequence <= store.lastSequence

        var candidateOutgoing: (key: String, snapshot: FyreNodeSnapshot)?
        if startsWithReset,
           !isStaleReset,
           navigation.maxSnapshots > 0,
           navigation.rootEntry != nil,
           let previousRoot = store.root,
           let outgoingKey = navigation.activeCommittedEntryKey ?? navigation.activeEntryKey
        {
            candidateOutgoing = (key: outgoingKey, snapshot: previousRoot.frozenSnapshot())
        }

        let result = store.apply(commit)
        switch result {
        case .applied:
            if let candidateOutgoing {
                pendingOutgoingSnapshot = candidateOutgoing
            }
            // Note: do NOT clear `pendingOutgoingSnapshot` on intervening incremental commits
            // arriving before the matching navigation event.

        case .sequenceGap(let expected, let received):
            pendingOutgoingSnapshot = nil
            FyreDiagnostics.emit(
                severity: .warning,
                category: .commit,
                code: "FYRE-BRIDGE-001",
                message: "RenderCommit sequence gap: expected \(expected), received \(received) — requesting full document resync.",
                hint: "Check that host commits are delivered strictly in order without dropping frames.",
                session: self
            )
            let host = engine.host
            let tabID = id
            enqueueOutbound {
                await host.requestResync(tabID: tabID)
            }
        }
    }

    func receiveNavigation(_ event: FyreNavigationEvent) {
        guard !isInvalidated else { return }

        if lastNavigationError != nil {
            lastNavigationError = nil
        }
        if lastFailedNavigationURL != nil {
            lastFailedNavigationURL = nil
        }

        let previousPathEntries = navigation.path
        if let pending = pendingOutgoingSnapshot {
            pendingOutgoingSnapshot = nil
            navigation.handleNavigationEvent(
                event,
                outgoingSnapshot: pending.snapshot,
                outgoingEntryKey: pending.key
            )
        } else {
            navigation.handleNavigationEvent(event, currentRoot: store.root)
        }
        scheduleNavigationWatchdogs(previousPathEntries: previousPathEntries)
    }

    func receiveDialog(_ request: FyreDialogRequest) {
        guard !isInvalidated else {
            let host = engine.host
            let requestID = request.id
            Task {
                await host.respondToDialog(requestID: requestID, response: .dismissed)
            }
            return
        }

        if activeDialog == nil && pendingDialogs.isEmpty {
            activeDialog = request
        } else {
            pendingDialogs.append(request)
            if activeDialog == nil {
                promoteNextPendingDialogIfNeeded()
            }
        }
    }

    func receiveNavigationFailure(url: URL, errorDescription: String) {
        guard !isInvalidated else { return }

        lastFailedNavigationURL = url
        lastNavigationError = errorDescription
        FyreDiagnostics.emit(
            severity: .error,
            category: .navigation,
            code: "FYRE-NAV-003",
            message: "Navigation failed for '\(url.absoluteString)': \(errorDescription)",
            hint: "Verify the route is registered/reachable and returns well-formed VML markup.",
            session: self
        )
    }

    // MARK: - Presentation & Navigation Watchdog Hooks

    func noteFyreViewMounted(_ mounted: Bool) {
        isMountedInFyreView = mounted
        if !mounted {
            cancelAllWatchdogs()
            mountedModalIDs.removeAll()
            mountedDestinationIDs.removeAll()
            if hasMountedDestination {
                hasMountedDestination = false
            }
        }
    }

    func noteModalMounted(entryID: String) {
        mountedModalIDs.insert(entryID)
        cancelWatchdog(forKey: "modal:\(entryID)")
    }

    func noteModalUnmounted(entryID: String) {
        mountedModalIDs.remove(entryID)
    }

    func noteDestinationMounted(entryID: String) {
        mountedDestinationIDs.insert(entryID)
        if !hasMountedDestination {
            hasMountedDestination = true
        }
    }

    func noteDestinationUnmounted(entryID: String) {
        mountedDestinationIDs.remove(entryID)
        cancelWatchdog(forKey: "pop:\(entryID)")
        let stillHasMounted = !mountedDestinationIDs.isEmpty
        if hasMountedDestination != stillHasMounted {
            hasMountedDestination = stillHasMounted
        }
    }

    private func setWatchdog(_ task: Task<Void, Never>, forKey key: String) {
        let previous = lifecycleLock.withLock { state -> Task<Void, Never>? in
            let prev = state.watchdogTasks[key]
            state.watchdogTasks[key] = task
            return prev
        }
        previous?.cancel()
    }

    private func cancelWatchdog(forKey key: String) {
        let task = lifecycleLock.withLock { state in
            state.watchdogTasks.removeValue(forKey: key)
        }
        task?.cancel()
    }

    private func removeWatchdogEntry(forKey key: String) {
        lifecycleLock.withLock { state in
            _ = state.watchdogTasks.removeValue(forKey: key)
        }
    }

    private func cancelAllWatchdogs() {
        let tasks = lifecycleLock.withLock { state -> [Task<Void, Never>] in
            let all = Array(state.watchdogTasks.values)
            state.watchdogTasks.removeAll()
            return all
        }
        for task in tasks {
            task.cancel()
        }
    }

    private func scheduleNavigationWatchdogs(previousPathEntries: [NavigationCoordinator.StackEntry]) {
        guard isMountedInFyreView, !isInvalidated else { return }

        // 1. Verify requested modal sheet / full-screen cover actually mounts in SwiftUI.
        if let modalEntry = navigation.activeFullScreenCover ?? navigation.activeSheet {
            let modalKind = (navigation.activeFullScreenCover != nil) ? "fullScreenCover" : "sheet"
            let key = "modal:\(modalEntry.id)"
            let delay = presentationWatchdogDelay
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.isMountedInFyreView, !self.isInvalidated else { return }
                self.removeWatchdogEntry(forKey: key)
                let stillRequested =
                    self.navigation.activeSheet?.id == modalEntry.id
                    || self.navigation.activeFullScreenCover?.id == modalEntry.id
                guard stillRequested, !self.mountedModalIDs.contains(modalEntry.id) else { return }
                FyreDiagnostics.emit(
                    severity: .error,
                    category: .presentation,
                    code: "FYRE-NAV-001",
                    message: "Requested \(modalKind) '\(modalEntry.url.path)' was never presented by SwiftUI.",
                    hint: "Ensure FyreView is hosted in a visible window and no ancestor modifier (such as .inspector(...) inside NavigationSplitView detail or a colliding .sheet) is blocking presentation.",
                    session: self,
                    dedupeKey: "watchdog-modal:\(modalEntry.id)"
                )
            }
            setWatchdog(task, forKey: key)
        }

        // 2. Verify popped NavigationStack destinations actually unmount in SwiftUI.
        let currentPathIDs = Set(navigation.path.map(\.id))
        for entry in previousPathEntries where !currentPathIDs.contains(entry.id) {
            guard mountedDestinationIDs.contains(entry.id) else { continue }
            let key = "pop:\(entry.id)"
            let delay = presentationWatchdogDelay
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.isMountedInFyreView, !self.isInvalidated else { return }
                self.removeWatchdogEntry(forKey: key)
                let stillPopped = !self.navigation.path.contains { $0.id == entry.id }
                guard stillPopped, self.mountedDestinationIDs.contains(entry.id) else { return }
                FyreDiagnostics.emit(
                    severity: .error,
                    category: .navigation,
                    code: "FYRE-NAV-002",
                    message: "NavigationStack destination '\(entry.url.path)' remained mounted after pop/popToRoot (coordinator path count = \(self.navigation.path.count)).",
                    hint: "On macOS, ensure .inspector(...) is attached outside NavigationSplitView (not inside its detail column) and avoid nesting conflicting NavigationStacks.",
                    session: self,
                    dedupeKey: "watchdog-pop:\(entry.id)"
                )
            }
            setWatchdog(task, forKey: key)
        }
    }

    // MARK: - Non-Blocking Input & Control Dispatch

    /// Activates (clicks/taps) a node.
    public func activate(_ nodeID: FyreNodeID) {
        dispatchInput(.activate(nodeID: nodeID))
    }

    /// Dispatches a live form control edit and optimistically mirrors it on the node.
    public func editControl(_ nodeID: FyreNodeID, state: FyreControlState) {
        if let node = store.node(for: nodeID), node.controlState != state {
            node.controlState = state
        }
        dispatchInput(.editControl(nodeID: nodeID, state: state))
    }

    /// Dispatches a keyboard event targeted at `nodeID` (or the focused element if `nil`).
    public func dispatchKey(
        _ nodeID: FyreNodeID?,
        key: String,
        code: String = "",
        isDown: Bool = true,
        modifiers: FyreKeyModifiers = []
    ) {
        dispatchInput(
            .key(
                nodeID: nodeID,
                key: key,
                code: code,
                isDown: isDown,
                modifiers: modifiers
            )
        )
    }

    /// Dispatches an IME text composition event.
    public func dispatchIME(_ nodeID: FyreNodeID, phase: FyreIMEPhase, text: String) {
        dispatchInput(.ime(nodeID: nodeID, phase: phase, text: text))
    }

    /// Updates focus to `nodeID` (or clears focus when `nil`).
    public func setFocus(_ nodeID: FyreNodeID?) {
        dispatchInput(.focus(nodeID: nodeID))
    }

    /// Reports hover state changes for `nodeID`.
    public func setHover(_ nodeID: FyreNodeID, isHovering: Bool) {
        dispatchInput(.hover(nodeID: nodeID, isHovering: isHovering))
    }

    /// Dispatches a named custom DOM event with an optional JSON-encoded detail payload.
    public func dispatchCustomEvent(
        _ nodeID: FyreNodeID,
        name: String,
        detailJSON: String? = nil
    ) {
        dispatchInput(.customEvent(nodeID: nodeID, name: name, detailJSON: detailJSON))
    }

    /// Encodes `detail` safely as JSON and dispatches a custom DOM event.
    public func dispatchCustomEvent(
        _ nodeID: FyreNodeID,
        name: String,
        detail: [String: Any]
    ) {
        guard JSONSerialization.isValidJSONObject(detail) else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .event,
                code: "FYRE-EVT-001",
                message: "Invalid JSON detail payload for custom event '\(name)' — event dropped.",
                hint: "Ensure all values in custom event detail dictionaries are JSON-serializable (String, Number, Bool, Array, Dictionary, NSNull).",
                session: self
            )
            return
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: detail, options: [])
            let json = String(decoding: data, as: UTF8.self)
            dispatchCustomEvent(nodeID, name: name, detailJSON: json)
        } catch {
            FyreDiagnostics.emit(
                severity: .error,
                category: .event,
                code: "FYRE-EVT-001",
                message: "Failed to serialize custom event '\(name)': \(error.localizedDescription)",
                hint: "Verify that custom event detail values are finite numbers and valid JSON types.",
                session: self
            )
        }
    }

    /// Updates a two-way bound attribute on `nodeID` and notifies the engine with `eventName`.
    public func updateBinding(
        _ nodeID: FyreNodeID,
        attributeName: String,
        value: String?,
        eventName: String,
        detailJSON: String? = nil
    ) {
        if let node = store.node(for: nodeID) {
            if let value {
                node.setAttribute(attributeName, value: value)
            } else {
                node.removeAttribute(attributeName)
            }
        }

        dispatchInput(
            .attributeMutation(
                nodeID: nodeID,
                name: attributeName,
                value: value,
                eventName: eventName,
                detailJSON: detailJSON
            )
        )
    }

    // MARK: - Navigation & Dialog Actions

    /// Navigates this tab to `url`.
    public func navigate(to url: URL) {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.navigate(tabID: tabID, url: url)
        }
    }

    /// Navigates one step back in this tab's session history.
    public func goBack() {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.goBack(tabID: tabID)
        }
    }

    /// Navigates one step forward in this tab's session history.
    public func goForward() {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.goForward(tabID: tabID)
        }
    }

    /// Traverses this tab's session history atomically by `delta` steps
    /// (negative for back, positive for forward).
    public func goHistory(delta: Int) {
        guard delta != 0 else { return }
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.goHistory(tabID: tabID, delta: delta)
        }
    }

    /// Reloads the current page in this tab.
    public func reload() {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.reload(tabID: tabID)
        }
    }

    /// Delivers the user's response to ``activeDialog``, clears the active prompt,
    /// and promotes the next queued dialog (if any) on the next main-actor turn.
    public func respondToDialog(_ response: FyreDialogResponse) {
        guard let request = activeDialog else { return }
        activeDialog = nil

        let host = engine.host
        let requestID = request.id
        enqueueOutbound {
            await host.respondToDialog(requestID: requestID, response: response)
        }

        promoteNextPendingDialogIfNeeded()
    }

    private func promoteNextPendingDialogIfNeeded() {
        guard !isInvalidated, activeDialog == nil, !pendingDialogs.isEmpty else { return }
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self,
                  !self.isInvalidated,
                  self.activeDialog == nil,
                  !self.pendingDialogs.isEmpty
            else {
                return
            }
            self.activeDialog = self.pendingDialogs.removeFirst()
        }
    }

    // MARK: - Viewport, Visibility, CSS Env & Layout Coalescing

    /// Reports tab visibility changes to the engine host.
    public func setVisibility(_ visible: Bool) {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.setVisibility(tabID: tabID, visible: visible)
        }
    }

    /// Updates both ``geometry`` and the engine host with new viewport metrics.
    public func setViewport(_ metrics: FyreViewportMetrics) {
        geometry.updateViewport(metrics)
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.setViewport(tabID: tabID, metrics: metrics)
        }
    }

    /// Reports CSS environment variables (safe areas, keyboard inset, dynamic type scale).
    public func setCSSEnv(_ env: FyreCSSEnv) {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.setCSSEnv(tabID: tabID, env: env)
        }
    }

    /// Coalesces bursts of layout geometry updates into a single `notifyLayoutUpdated`
    /// notification per main-actor turn.
    public func notifyLayoutUpdated() {
        guard !isInvalidated, !layoutUpdatePending else { return }
        layoutUpdatePending = true

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !self.isInvalidated else { return }
            self.layoutUpdatePending = false
            let host = self.engine.host
            let tabID = self.id
            self.enqueueOutbound {
                await host.notifyLayoutUpdated(tabID: tabID)
            }
        }
    }

    // MARK: - Diagnostics

    /// Records a diagnostic entry (capped at 20 entries) and optionally logs it via `os.Logger`.
    public func recordDiagnostic(
        _ message: String,
        category: String = "general",
        severity: FyreDiagnosticSeverity = .warning,
        code: String? = nil,
        hint: String? = nil,
        logToOSLog: Bool = true
    ) {
        if logToOSLog {
            switch severity {
            case .info:
                Self.logger.info("[\(category, privacy: .public)] \(message, privacy: .public)")
            case .warning:
                Self.logger.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
            case .error:
                Self.logger.error("[\(category, privacy: .public)] \(message, privacy: .public)")
            }
        }
        debugDiagnostics.append(
            FyreDebugDiagnostic(
                severity: severity,
                code: code,
                category: category,
                message: message,
                hint: hint
            )
        )
        if debugDiagnostics.count > Self.maxDiagnostics {
            debugDiagnostics.removeFirst(debugDiagnostics.count - Self.maxDiagnostics)
        }
    }

    /// Clears all recorded debug diagnostics.
    public func clearDiagnostics() {
        debugDiagnostics.removeAll()
    }

    /// Clears ``lastNavigationError`` and ``lastFailedNavigationURL`` (for example,
    /// when the user dismisses an inline error banner).
    public func clearNavigationError() {
        lastNavigationError = nil
        lastFailedNavigationURL = nil
    }

    /// Schedules ``recordDiagnostic(_:category:severity:code:hint:logToOSLog:)`` asynchronously
    /// on the main actor so callers inside a SwiftUI `View.body` never mutate `@Observable` state
    /// during a view update.
    public func scheduleDiagnostic(
        _ message: String,
        category: String = "resiliency",
        severity: FyreDiagnosticSeverity = .warning,
        code: String? = nil,
        hint: String? = nil,
        logToOSLog: Bool = true
    ) {
        Task { @MainActor [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.recordDiagnostic(
                message,
                category: category,
                severity: severity,
                code: code,
                hint: hint,
                logToOSLog: logToOSLog
            )
        }
    }

    // MARK: - Private Serialized Outbound FIFO Pump

    private func enqueueOutbound(_ operation: @escaping @Sendable () async -> Void) {
        guard !isInvalidated else { return }
        outboundContinuation.yield(operation)
    }

    private func dispatchInput(_ event: FyreInputEvent) {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.dispatchInput(tabID: tabID, event: event)
        }
    }
}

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

/// Programmatic scroll command dispatched from the engine (`scrollTo` / `scrollIntoView`)
/// and consumed by mounted SwiftUI `<ScrollView>` containers.
public struct FyreScrollCommand: Identifiable, Sendable, Equatable {
    public enum Target: Sendable, Equatable {
        case offset(containerNodeID: FyreNodeID, x: Double, y: Double)
        case node(nodeID: FyreNodeID, anchor: FyreScrollAnchor)
    }

    public let id: UInt64
    public let target: Target
    public let animated: Bool

    public init(id: UInt64, target: Target, animated: Bool) {
        self.id = id
        self.target = target
        self.animated = animated
    }
}

/// Manages the reactive document store, layout geometry, navigation coordinator,
/// modal dialogs, and strictly serialized non-blocking event dispatch for a single browser tab.
@Observable
@MainActor
public final class FyreTabSession: Identifiable {
    private static let maxDiagnostics = 20
    private static let maxHistoryTraversalSteps = 1_024

    private struct PendingGeometryUpdate {
        let nodeID: FyreNodeID
        let instanceID: UInt64
        let frame: FyreRect
        let isRendered: Bool
        let zOrderBase: Int
        let renderedText: String?
    }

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

    /// Observable count of dialogs currently queued behind ``activeDialog``.
    public private(set) var pendingDialogCount: Int = 0

    /// Observable count of nodes currently tracked in ``geometry``, updated only when
    /// the count actually changes during geometry flushes or document mutations.
    public private(set) var trackedGeometryCount: Int = 0

    /// Bounded ring of recent diagnostic messages (capped at 20 entries).
    public var debugDiagnostics: [FyreDebugDiagnostic] = []

    /// Monotonically incremented whenever a new diagnostic is recorded, enabling
    /// dismissible overlays to resurface reliably even after the 20-entry ring wraps.
    public private(set) var diagnosticsRevision: UInt64 = 0

    #if DEBUG
    /// Node currently highlighted by DevTools `Overlay.highlightNode` inspection, if any.
    public private(set) var highlightedNodeID: FyreNodeID?

    /// Optional custom label displayed in the DevTools highlight callout pill.
    public private(set) var highlightLabel: String?

    /// Incremented on geometry flushes ONLY while ``highlightedNodeID`` is active
    /// so the DevTools highlight overlay tracks layout updates with zero overhead when off.
    public private(set) var geometryRevision: UInt64 = 0
    #endif

    /// Description of the most recent navigation failure, cleared on successful navigation.
    public var lastNavigationError: String?

    /// URL of the most recent failed navigation, used by Retry actions and cleared on success.
    public private(set) var lastFailedNavigationURL: URL?

    /// Live connection and loading lifecycle state for this tab session.
    public private(set) var connectionState: FyreConnectionState = .launch

    /// Structured metadata for the most recent navigation failure, cleared on successful navigation.
    public private(set) var lastNavigationFailure: FyreNavigationFailure?

    /// Canonical origin key (e.g. `https://example.com`) associated with this tab session,
    /// used to scope persisted VML §3.3 `<head>` lifecycle templates.
    public private(set) var activeOrigin: String?

    /// Whether the current document root contains a committed renderable `<body>` (or bare VML view tree).
    public private(set) var hasRenderedBody: Bool = false

    /// External `<link rel="stylesheet" href="...">` (VSS) stylesheet URLs parsed from `<head>`, in document order.
    public private(set) var headStyleURLs: [String] = []

    /// Whether at least one `NavigationStack` destination view is currently mounted for this session.
    public private(set) var hasMountedDestination: Bool = false

    /// Synchronously tracks the node ID most recently targeted by ``setFocus(_:)``
    /// (and synced with server `.setFocus` commits) so blur handlers firing during
    /// focus transfer can tell whether another field already claimed focus.
    public private(set) var pendingFocusNodeID: FyreNodeID?

    /// Monotonically incremented on each local ``editControl(_:state:)`` call.
    public private(set) var outboundEditRevision: UInt64 = 0

    /// Most recent programmatic scroll command (`scrollTo` / `scrollIntoView`), observed by `<ScrollView>`.
    public private(set) var latestScrollCommand: FyreScrollCommand?

    @ObservationIgnored
    private var nextScrollCommandID: UInt64 = 0

    /// Refcounted mounted destination map tracked by `@Observable` so
    /// ``isDestinationMounted(_:)`` triggers SwiftUI updates when a destination mounts/unmounts.
    private var mountedDestinationCounts: [String: Int] = [:]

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
    private var dialogPromotionTask: Task<Void, Never>?

    @ObservationIgnored
    private var layoutUpdatePending: Bool = false

    @ObservationIgnored
    private var pendingGeometryUpdates: [FyreNodeID: PendingGeometryUpdate] = [:]
    @ObservationIgnored
    private var triggeredFontFaceDescriptors: [FyreNodeID: FyreFontFaceDescriptor] = [:]

    @ObservationIgnored
    private var triggeredHeadFontFaceDescriptors: Set<FyreFontFaceDescriptor> = []

    @ObservationIgnored
    private var headFontLoadTasks: [UUID: Task<Void, Never>] = [:]

    @ObservationIgnored
    private var pendingHeadTemplatesWithoutOrigin: FyreLifecycleTemplateSet?

    @ObservationIgnored
    private var loggedHeadStyleURLs: Set<String> = []

    @ObservationIgnored
    private var geometryFlushPending: Bool = false

    @ObservationIgnored
    private var viewportUpdatePending: Bool = false

    @ObservationIgnored
    private var latestPendingViewport: FyreViewportMetrics?

    @ObservationIgnored
    private var lastSentViewport: FyreViewportMetrics?

    @ObservationIgnored
    private var cssEnvUpdatePending: Bool = false

    @ObservationIgnored
    private var latestPendingCSSEnv: FyreCSSEnv?

    @ObservationIgnored
    private var lastSentCSSEnv: FyreCSSEnv?

    @ObservationIgnored
    private var lastHoverStateByNode: [FyreNodeID: Bool] = [:]

    @ObservationIgnored
    private var pendingOutgoingSnapshot: (key: String, snapshot: FyreNodeSnapshot)?

    @ObservationIgnored
    private var awaitingResyncReset: Bool = false

    /// Watchdog delay before flagging a SwiftUI sheet or pop transition that never materialized.
    @ObservationIgnored
    public var presentationWatchdogDelay: Duration = .milliseconds(750)

    /// Brief delay after dismissing an alert before promoting the next queued dialog
    /// so SwiftUI alert dismissal callbacks settle cleanly.
    @ObservationIgnored
    public var dialogPromotionDelay: Duration = .milliseconds(50)

    @ObservationIgnored
    private var fyreViewMountCount: Int = 0

    @ObservationIgnored
    private var mountedModalCounts: [String: Int] = [:]

    private var isMountedInFyreView: Bool {
        fyreViewMountCount > 0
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
            let pumpTask = outboundPumpTask
            let host = hostRef
            let tabID = id
            Task {
                await pumpTask.value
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
        dialogPromotionTask?.cancel()
        dialogPromotionTask = nil
        pendingOutgoingSnapshot = nil
        awaitingResyncReset = false
        layoutUpdatePending = false
        geometryFlushPending = false
        pendingGeometryUpdates.removeAll(keepingCapacity: false)
        triggeredFontFaceDescriptors.removeAll(keepingCapacity: false)
        triggeredHeadFontFaceDescriptors.removeAll(keepingCapacity: false)
        if !headFontLoadTasks.isEmpty {
            let tasks = Array(headFontLoadTasks.values)
            headFontLoadTasks.removeAll(keepingCapacity: false)
            for task in tasks {
                task.cancel()
            }
        }
        pendingHeadTemplatesWithoutOrigin = nil
        loggedHeadStyleURLs.removeAll(keepingCapacity: false)
        if lastNavigationFailure != nil {
            lastNavigationFailure = nil
        }
        if !headStyleURLs.isEmpty {
            headStyleURLs = []
        }
        if trackedGeometryCount != 0 {
            trackedGeometryCount = 0
        }
        viewportUpdatePending = false
        latestPendingViewport = nil
        lastSentViewport = nil
        cssEnvUpdatePending = false
        latestPendingCSSEnv = nil
        lastSentCSSEnv = nil
        lastHoverStateByNode.removeAll(keepingCapacity: false)
        if pendingFocusNodeID != nil {
            pendingFocusNodeID = nil
        }
        if latestScrollCommand != nil {
            latestScrollCommand = nil
        }
        #if DEBUG
        if highlightedNodeID != nil {
            highlightedNodeID = nil
        }
        if highlightLabel != nil {
            highlightLabel = nil
        }
        #endif
        fyreViewMountCount = 0
        mountedModalCounts.removeAll()
        mountedDestinationCounts.removeAll()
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
        syncPendingDialogCount()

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

    /// Awaits completion of all enqueued outbound operations after ``invalidate()`` finishes the pump.
    func awaitOutboundPumpDrained() async {
        await outboundPumpTask.value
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

    /// Associates this tab session with its initial navigation origin and preloads any
    /// persisted VML §3.3 `<head>` lifecycle templates for that origin.
    func setInitialOrigin(for url: URL?) {
        guard !isInvalidated else { return }
        if let origin = FyreLifecycleTemplateStore.originKey(for: url) {
            if activeOrigin != origin {
                activeOrigin = origin
            }
            engine.lifecycleTemplates.preloadOrigin(origin)
            if let pending = pendingHeadTemplatesWithoutOrigin {
                pendingHeadTemplatesWithoutOrigin = nil
                engine.lifecycleTemplates.updateRemoteTemplates(pending, forOrigin: origin)
            }
        }
        if url != nil && !hasRenderedBody && connectionState != .connecting {
            connectionState = .connecting
        }
    }

    /// Applies an explicit host-reported connection/loading lifecycle state transition.
    func receiveConnectionState(_ state: FyreConnectionState) {
        guard !isInvalidated else { return }
        if connectionState != state {
            connectionState = state
        }
        if case let .error(failure) = state {
            lastNavigationFailure = failure
            lastNavigationError = failure.message
            lastFailedNavigationURL = failure.url
            if activeOrigin == nil, let origin = FyreLifecycleTemplateStore.originKey(for: failure.url) {
                activeOrigin = origin
                engine.lifecycleTemplates.preloadOrigin(origin)
            }
        }
    }

    func receiveCommit(_ commit: RenderCommit) {
        guard !isInvalidated else { return }

        let startsWithReset: Bool
        if case .resetDocument = commit.ops.first {
            startsWithReset = true
        } else {
            startsWithReset = false
        }

        let isFreshReset = startsWithReset
            && FyreNodeStore.isFreshResetSequence(commit.sequence, after: store.lastSequence)

        let wasAwaitingResync = awaitingResyncReset && isFreshReset

        var candidateOutgoing: (key: String, snapshot: FyreNodeSnapshot)?
        if isFreshReset,
           !wasAwaitingResync,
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
            if isFreshReset {
                pendingGeometryUpdates.removeAll(keepingCapacity: true)
                triggeredFontFaceDescriptors.removeAll(keepingCapacity: true)
                triggeredHeadFontFaceDescriptors.removeAll(keepingCapacity: true)
                lastHoverStateByNode.removeAll(keepingCapacity: true)
                if latestScrollCommand != nil {
                    latestScrollCommand = nil
                }
                #if DEBUG
                if highlightedNodeID != nil {
                    highlightedNodeID = nil
                    highlightLabel = nil
                }
                #endif
            }
            syncTrackedGeometryCount()
            if wasAwaitingResync {
                awaitingResyncReset = false
                pendingOutgoingSnapshot = nil
            } else if let candidateOutgoing {
                pendingOutgoingSnapshot = candidateOutgoing
            }
            // Note: do NOT clear `pendingOutgoingSnapshot` on intervening incremental commits
            // arriving before the matching navigation event.

            // Keep `pendingFocusNodeID` synced when server updates focus, resets the document,
            // or removes the node that had pending focus.
            let touchedFocus = commit.ops.contains { op in
                switch op {
                case .setFocus, .resetDocument:
                    return true
                default:
                    return false
                }
            }
            if touchedFocus || (pendingFocusNodeID.map { store.node(for: $0) == nil } ?? false) {
                if pendingFocusNodeID != store.focusedNodeID {
                    pendingFocusNodeID = store.focusedNodeID
                }
            }

            // Dispatch any programmatic scroll commands and declarative <FontFace> loads
            // after structural mutations complete.
            for op in commit.ops {
                switch op {
                case let .scrollTo(nodeID, x, y, animated):
                    scrollTo(containerNodeID: nodeID, x: x, y: y, animated: animated)
                case let .scrollIntoView(nodeID, anchor, animated):
                    scrollIntoView(nodeID: nodeID, anchor: anchor, animated: animated)
                default:
                    break
                }
            }
            processFontFaceDeclarations(from: commit)

            let previouslyHadRenderedBody = hasRenderedBody
            let bodyRendered = Self.containsRenderableBody(in: store.root)
            if hasRenderedBody != bodyRendered {
                hasRenderedBody = bodyRendered
            }

            if let root = store.root {
                let currentBaseURL = navigation.activeSheet?.url
                    ?? navigation.activeFullScreenCover?.url
                    ?? navigation.path.last?.url
                    ?? navigation.rootEntry?.url
                let headResult = FyreLifecycleTemplateSet.extractHead(from: root, baseURL: currentBaseURL)
                if !headResult.templates.isEmpty {
                    if let origin = activeOrigin {
                        pendingHeadTemplatesWithoutOrigin = nil
                        engine.lifecycleTemplates.updateRemoteTemplates(headResult.templates, forOrigin: origin)
                    } else {
                        pendingHeadTemplatesWithoutOrigin = headResult.templates
                    }
                }

                for descriptor in headResult.fontFaces {
                    triggerHeadFontFaceIfNeeded(descriptor)
                }

                if headStyleURLs != headResult.styleURLs {
                    headStyleURLs = headResult.styleURLs
                    if !headResult.styleURLs.isEmpty {
                        let unseen = headResult.styleURLs.filter { loggedHeadStyleURLs.insert($0).inserted }
                        if !unseen.isEmpty {
                            FyreLoggers.dom.info(
                                "Parsed external <link rel=\"stylesheet\"> (VSS) reference(s) from <head>: \(unseen.joined(separator: ", "), privacy: .public)"
                            )
                        }
                    }
                }
            } else if !headStyleURLs.isEmpty {
                headStyleURLs = []
            }

            if bodyRendered {
                // Clear stale launch/connecting state (or recover on a fresh/first body commit)
                // even when NWPathMonitor reports offline — e.g. a PWA Service Worker cache hit.
                if isFreshReset
                    || !previouslyHadRenderedBody
                    || connectionState == .launch
                    || connectionState == .connecting
                {
                    if connectionState != .connected {
                        connectionState = .connected
                    }
                }
            }

        case .sequenceGap(let expected, let received):
            pendingOutgoingSnapshot = nil
            awaitingResyncReset = true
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

    /// Iteratively determines whether `root` contains a committed renderable `<body>`
    /// (including an explicit empty `<body></body>`) or a bare VML view/text tree.
    static func containsRenderableBody(in root: FyreNode?) -> Bool {
        guard let root else { return false }
        var stack: [FyreNode] = [root]
        while let node = stack.popLast() {
            switch node.kind {
            case .document, .documentFragment:
                for child in node.children.reversed() {
                    stack.append(child)
                }
            case .element:
                switch node.tagName {
                case "vml":
                    for child in node.children.reversed() {
                        stack.append(child)
                    }
                case "body":
                    return true
                case "head", "link", "meta", "title", "script", "style":
                    continue
                default:
                    return true
                }
            case .text:
                if !node.textValue.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
                    return true
                }
            case .comment, .documentType, .template:
                continue
            }
        }
        return false
    }

    func receiveNavigation(_ event: FyreNavigationEvent) {
        guard !isInvalidated else { return }

        if let origin = FyreLifecycleTemplateStore.originKey(for: event.url) {
            if activeOrigin != origin {
                activeOrigin = origin
            }
            engine.lifecycleTemplates.preloadOrigin(origin)
            if let pending = pendingHeadTemplatesWithoutOrigin {
                pendingHeadTemplatesWithoutOrigin = nil
                engine.lifecycleTemplates.updateRemoteTemplates(pending, forOrigin: origin)
            }
        }

        if lastNavigationFailure != nil {
            lastNavigationFailure = nil
        }
        if lastNavigationError != nil {
            lastNavigationError = nil
        }
        if lastFailedNavigationURL != nil {
            lastFailedNavigationURL = nil
        }
        if hasRenderedBody && connectionState != .connected {
            connectionState = .connected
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
        if let root = store.root {
            // Re-scan root for any relative-URL <FontFace src="/fonts/..."> declared before navigation committed.
            processFontFaceSubtree(root, baseURL: event.url)
        }
        scheduleNavigationWatchdogs(previousPathEntries: previousPathEntries)
    }

    private func processFontFaceDeclarations(from commit: RenderCommit) {
        let baseURL = navigation.activeSheet?.url
            ?? navigation.activeFullScreenCover?.url
            ?? navigation.path.last?.url
            ?? navigation.rootEntry?.url

        for op in commit.ops {
            switch op {
            case .resetDocument:
                if let root = store.root {
                    processFontFaceSubtree(root, baseURL: baseURL)
                }
            case let .insertSubtree(_, _, subtree):
                if let insertedNode = store.node(for: subtree.id) {
                    processFontFaceSubtree(insertedNode, baseURL: baseURL)
                }
            case let .setAttribute(nodeID, _, _), let .removeAttribute(nodeID, _):
                if let node = store.node(for: nodeID), node.tagName == "FontFace" {
                    triggerFontFaceIfValid(node, baseURL: baseURL)
                }
            default:
                break
            }
        }
    }

    private func processFontFaceSubtree(_ root: FyreNode, baseURL: URL?) {
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element && current.tagName == "FontFace" {
                triggerFontFaceIfValid(current, baseURL: baseURL)
                continue
            }
            if !current.children.isEmpty {
                for child in current.children.reversed() {
                    stack.append(child)
                }
            }
        }
    }

    private func triggerFontFaceIfValid(_ node: FyreNode, baseURL: URL?) {
        guard let descriptor = FontFaceView.descriptor(for: node, baseURL: baseURL) else {
            return
        }
        if triggeredFontFaceDescriptors[node.id] == descriptor {
            return
        }
        triggeredFontFaceDescriptors[node.id] = descriptor
        engine.loadDeclarativeFontFace(
            descriptor,
            nodeID: node.id,
            session: self,
            emitLoadEvent: node.attributeValue(for: "onload") != nil,
            emitErrorEvent: node.attributeValue(for: "onerror") != nil
        )
    }

    private func triggerHeadFontFaceIfNeeded(_ descriptor: FyreFontFaceDescriptor) {
        guard !triggeredFontFaceDescriptors.values.contains(descriptor),
              triggeredHeadFontFaceDescriptors.insert(descriptor).inserted
        else {
            return
        }
        let taskID = UUID()
        let registry = engine.fontRegistry
        let task = Task { @MainActor [weak self] in
            defer {
                self?.headFontLoadTasks.removeValue(forKey: taskID)
            }
            guard !Task.isCancelled else { return }
            do {
                _ = try await registry.loadFont(descriptor)
            } catch is CancellationError {
                return
            } catch {
                FyreLoggers.media.warning(
                    "Head <FontFace> '\(descriptor.family, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        headFontLoadTasks[taskID] = task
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
            syncPendingDialogCount()
            if activeDialog == nil {
                promoteNextPendingDialogIfNeeded()
            }
        }
    }

    func receiveNavigationFailure(_ failure: FyreNavigationFailure) {
        guard !isInvalidated else { return }

        pendingOutgoingSnapshot = nil
        awaitingResyncReset = false
        navigation.cancelPendingUserPop()

        lastNavigationFailure = failure
        lastFailedNavigationURL = failure.url
        lastNavigationError = failure.message

        if activeOrigin == nil, let origin = FyreLifecycleTemplateStore.originKey(for: failure.url) {
            activeOrigin = origin
            engine.lifecycleTemplates.preloadOrigin(origin)
            if let pending = pendingHeadTemplatesWithoutOrigin {
                pendingHeadTemplatesWithoutOrigin = nil
                engine.lifecycleTemplates.updateRemoteTemplates(pending, forOrigin: origin)
            }
        }

        let nextState: FyreConnectionState = failure.isOffline
            ? .disconnected(reason: failure.message)
            : .error(failure)
        if connectionState != nextState {
            connectionState = nextState
        }

        FyreDiagnostics.emit(
            severity: .error,
            category: .navigation,
            code: "FYRE-NAV-003",
            message: "Navigation failed for '\(failure.url.absoluteString)': \(failure.message)",
            hint: "Verify the route is registered/reachable and returns well-formed VML markup.",
            session: self
        )
    }

    func receiveNavigationFailure(url: URL, errorDescription: String) {
        receiveNavigationFailure(
            FyreNavigationFailure(
                url: url,
                message: errorDescription,
                statusCode: nil,
                isOffline: false
            )
        )
    }

    // MARK: - Presentation & Navigation Watchdog Hooks

    func noteFyreViewMounted(_ mounted: Bool) {
        if mounted {
            fyreViewMountCount += 1
        } else {
            fyreViewMountCount = max(0, fyreViewMountCount - 1)
            if fyreViewMountCount == 0 {
                cancelAllWatchdogs()
                mountedModalCounts.removeAll()
                mountedDestinationCounts.removeAll()
                if hasMountedDestination {
                    hasMountedDestination = false
                }
            }
        }
    }

    func noteModalMounted(entryID: String) {
        mountedModalCounts[entryID, default: 0] += 1
        cancelWatchdog(forKey: "modal:\(entryID)")
    }

    func noteModalUnmounted(entryID: String) {
        guard let count = mountedModalCounts[entryID] else { return }
        if count <= 1 {
            mountedModalCounts.removeValue(forKey: entryID)
        } else {
            mountedModalCounts[entryID] = count - 1
        }
    }

    /// Registers a mounted `NavigationStack` destination entry using reference counting
    /// so overlapping push/pop transitions never misreport modal ownership.
    public func registerMountedDestination(_ id: String) {
        mountedDestinationCounts[id, default: 0] += 1
        if !hasMountedDestination {
            hasMountedDestination = true
        }
    }

    /// Unregisters a mounted `NavigationStack` destination entry using reference counting.
    public func unregisterMountedDestination(_ id: String) {
        guard let count = mountedDestinationCounts[id] else {
            cancelWatchdog(forKey: "pop:\(id)")
            return
        }
        if count <= 1 {
            mountedDestinationCounts.removeValue(forKey: id)
            cancelWatchdog(forKey: "pop:\(id)")
        } else {
            mountedDestinationCounts[id] = count - 1
        }
        let stillHasMounted = !mountedDestinationCounts.isEmpty
        if hasMountedDestination != stillHasMounted {
            hasMountedDestination = stillHasMounted
        }
    }

    /// Returns whether the `NavigationStack` destination with identifier `id` is currently mounted.
    public func isDestinationMounted(_ id: String) -> Bool {
        (mountedDestinationCounts[id] ?? 0) > 0
    }

    func noteDestinationMounted(entryID: String) {
        registerMountedDestination(entryID)
    }

    func noteDestinationUnmounted(entryID: String) {
        unregisterMountedDestination(entryID)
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
                guard stillRequested, (self.mountedModalCounts[modalEntry.id] ?? 0) == 0 else { return }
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
            guard isDestinationMounted(entry.id) else { continue }
            let key = "pop:\(entry.id)"
            let delay = presentationWatchdogDelay
            let task = Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.isMountedInFyreView, !self.isInvalidated else { return }
                self.removeWatchdogEntry(forKey: key)
                let stillPopped = !self.navigation.path.contains { $0.id == entry.id }
                guard stillPopped, self.isDestinationMounted(entry.id) else { return }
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
        outboundEditRevision &+= 1
        if let node = store.node(for: nodeID) {
            node.outboundEditRevision &+= 1
            if node.controlState != state {
                node.controlState = state
            }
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

    /// Updates focus to `nodeID` (or clears focus when `nil`), synchronously updating
    /// ``pendingFocusNodeID`` before enqueuing the asynchronous host input event.
    public func setFocus(_ nodeID: FyreNodeID?) {
        if pendingFocusNodeID != nodeID {
            pendingFocusNodeID = nodeID
        }
        dispatchInput(.focus(nodeID: nodeID))
    }

    /// Reports hover state changes for `nodeID`, coalescing duplicate consecutive identical states.
    public func setHover(_ nodeID: FyreNodeID, isHovering: Bool) {
        if lastHoverStateByNode[nodeID] == isHovering {
            return
        }
        if isHovering {
            lastHoverStateByNode[nodeID] = true
        } else {
            lastHoverStateByNode[nodeID] = false
        }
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

    /// Updates a two-way bound attribute on `nodeID` through ``FyreNodeStore`` (keeping
    /// associated `controlState` synchronized) and notifies the engine with `eventName`.
    public func updateBinding(
        _ nodeID: FyreNodeID,
        attributeName: String,
        value: String?,
        eventName: String,
        detailJSON: String? = nil
    ) {
        store.applyLocalBindingMutation(
            nodeID: nodeID,
            attributeName: attributeName,
            value: value
        )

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
        if !isInvalidated, !hasRenderedBody {
            if let origin = FyreLifecycleTemplateStore.originKey(for: url) {
                if activeOrigin != origin {
                    activeOrigin = origin
                }
                engine.lifecycleTemplates.preloadOrigin(origin)
            }
            if connectionState != .connecting {
                connectionState = .connecting
            }
        }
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
    /// (negative for back, positive for forward), clamped to a safe step ceiling.
    public func goHistory(delta: Int) {
        guard delta != 0 else { return }
        let clampedDelta = min(max(delta, -Self.maxHistoryTraversalSteps), Self.maxHistoryTraversalSteps)
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.goHistory(tabID: tabID, delta: clampedDelta)
        }
    }

    /// Reloads the current page in this tab.
    public func reload() {
        if !isInvalidated, !hasRenderedBody, connectionState != .connecting {
            connectionState = .connecting
        }
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.reload(tabID: tabID)
        }
    }

    /// Delivers the user's response to ``activeDialog`` only if its identifier matches
    /// `requestID`, preventing stale dismissal callbacks from dismissing a newly promoted dialog.
    public func respondToDialog(requestID: UInt64, response: FyreDialogResponse) {
        guard let request = activeDialog, request.id == requestID else { return }
        activeDialog = nil

        let host = engine.host
        enqueueOutbound {
            await host.respondToDialog(requestID: requestID, response: response)
        }

        promoteNextPendingDialogIfNeeded()
    }

    /// Delivers the user's response to ``activeDialog``, clears the active prompt,
    /// and promotes the next queued dialog (if any) after a brief settle delay.
    public func respondToDialog(_ response: FyreDialogResponse) {
        guard let request = activeDialog else { return }
        respondToDialog(requestID: request.id, response: response)
    }

    private func promoteNextPendingDialogIfNeeded() {
        guard !isInvalidated, activeDialog == nil, !pendingDialogs.isEmpty else { return }
        dialogPromotionTask?.cancel()
        let delay = dialogPromotionDelay
        dialogPromotionTask = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            } else {
                await Task.yield()
            }
            guard !Task.isCancelled,
                  let self,
                  !self.isInvalidated,
                  self.activeDialog == nil,
                  !self.pendingDialogs.isEmpty
            else {
                return
            }
            self.dialogPromotionTask = nil
            self.activeDialog = self.pendingDialogs.removeFirst()
            self.syncPendingDialogCount()
        }
    }

    private func syncPendingDialogCount() {
        let count = pendingDialogs.count
        if pendingDialogCount != count {
            pendingDialogCount = count
        }
    }

    // MARK: - Viewport, Visibility, CSS Env & Batched Layout Coalescing

    /// Reports tab visibility changes to the engine host.
    public func setVisibility(_ visible: Bool) {
        let host = engine.host
        let tabID = id
        enqueueOutbound {
            await host.setVisibility(tabID: tabID, visible: visible)
        }
    }

    /// Updates ``geometry`` immediately and coalesces rapid viewport updates to the engine host.
    public func setViewport(_ metrics: FyreViewportMetrics) {
        geometry.updateViewport(metrics)
        guard !isInvalidated else { return }
        latestPendingViewport = metrics
        guard !viewportUpdatePending else { return }
        viewportUpdatePending = true

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !self.isInvalidated else { return }
            self.viewportUpdatePending = false
            guard let latest = self.latestPendingViewport else { return }
            self.latestPendingViewport = nil
            if self.lastSentViewport == latest {
                return
            }
            self.lastSentViewport = latest
            let host = self.engine.host
            let tabID = self.id
            self.enqueueOutbound {
                await host.setViewport(tabID: tabID, metrics: latest)
            }
        }
    }

    /// Reports CSS environment variables (safe areas, keyboard inset, dynamic type scale),
    /// coalescing and deduplicating rapid changes on the next main-actor turn.
    public func setCSSEnv(_ env: FyreCSSEnv) {
        guard !isInvalidated else { return }
        latestPendingCSSEnv = env
        guard !cssEnvUpdatePending else { return }
        cssEnvUpdatePending = true

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !self.isInvalidated else { return }
            self.cssEnvUpdatePending = false
            guard let latest = self.latestPendingCSSEnv else { return }
            self.latestPendingCSSEnv = nil
            if self.lastSentCSSEnv == latest {
                return
            }
            self.lastSentCSSEnv = latest
            let host = self.engine.host
            let tabID = self.id
            self.enqueueOutbound {
                await host.setCSSEnv(tabID: tabID, env: latest)
            }
        }
    }

    /// Combines an inherited/explicit `zIndex` base with tree pre-order paint order safely
    /// within 32-bit and 64-bit `Int` bounds.
    static func combineZOrder(base: Int, treePaintOrder: Int) -> Int {
        if base == 0 {
            return treePaintOrder
        }
        let clampedOrder = min(max(0, treePaintOrder), 16_383)
        let (sum, overflow) = base.addingReportingOverflow(clampedOrder)
        if overflow {
            return base >= 0 ? Int.max : Int.min
        }
        return sum
    }

    /// Enqueues a node geometry update to be flushed in a single batched `GeometrySnapshot.updateNodes`
    /// call on the next main-actor turn.
    func enqueueGeometryUpdate(
        node: FyreNode,
        frame: FyreRect,
        isRendered: Bool,
        zOrderBase: Int,
        renderedText: String?
    ) {
        guard !isInvalidated else { return }
        node.lastReportedFrame = frame
        node.lastReportedIsRendered = isRendered
        node.lastReportedZOrderBase = zOrderBase
        if let renderedText {
            node.lastReportedRenderedText = renderedText
        }
        pendingGeometryUpdates[node.id] = PendingGeometryUpdate(
            nodeID: node.id,
            instanceID: node.instanceID,
            frame: frame,
            isRendered: isRendered,
            zOrderBase: zOrderBase,
            renderedText: isRendered ? node.lastReportedRenderedText : nil
        )
        scheduleGeometryFlushIfNeeded()
    }

    /// Records the resolved rendered text for `node` (e.g. from `<Text>` views) and
    /// schedules a batched geometry snapshot update if the node is currently rendered.
    public func updateRenderedText(_ text: String?, for node: FyreNode) {
        guard !isInvalidated, store.node(for: node.id) === node else { return }
        guard node.lastReportedRenderedText != text else { return }
        node.lastReportedRenderedText = text
        guard node.lastReportedIsRendered, let frame = node.lastReportedFrame else { return }
        pendingGeometryUpdates[node.id] = PendingGeometryUpdate(
            nodeID: node.id,
            instanceID: node.instanceID,
            frame: frame,
            isRendered: true,
            zOrderBase: node.lastReportedZOrderBase,
            renderedText: text
        )
        scheduleGeometryFlushIfNeeded()
    }

    private func scheduleGeometryFlushIfNeeded() {
        guard !isInvalidated, !geometryFlushPending else { return }
        geometryFlushPending = true
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.flushPendingGeometryUpdates()
        }
    }

    private func flushPendingGeometryUpdates() {
        geometryFlushPending = false
        guard !isInvalidated else {
            pendingGeometryUpdates.removeAll(keepingCapacity: false)
            return
        }
        guard !pendingGeometryUpdates.isEmpty else { return }

        let queued = pendingGeometryUpdates
        pendingGeometryUpdates.removeAll(keepingCapacity: true)

        let shiftedRenderedNodes = store.recomputePaintOrderIfNeeded()

        var batch: [(nodeID: FyreNodeID, frame: FyreRect, isRendered: Bool, zOrder: Int, renderedText: String?)] = []
        batch.reserveCapacity(queued.count + shiftedRenderedNodes.count)

        for (_, update) in queued {
            guard let liveNode = store.node(for: update.nodeID),
                  liveNode.instanceID == update.instanceID
            else {
                continue
            }
            let zOrder = Self.combineZOrder(
                base: update.zOrderBase,
                treePaintOrder: liveNode.treePaintOrder
            )
            batch.append((
                nodeID: update.nodeID,
                frame: update.frame,
                isRendered: update.isRendered,
                zOrder: zOrder,
                renderedText: update.renderedText
            ))
        }

        for shifted in shiftedRenderedNodes where queued[shifted.id] == nil {
            guard store.node(for: shifted.id) === shifted,
                  shifted.lastReportedIsRendered,
                  let frame = shifted.lastReportedFrame
            else {
                continue
            }
            let zOrder = Self.combineZOrder(
                base: shifted.lastReportedZOrderBase,
                treePaintOrder: shifted.treePaintOrder
            )
            batch.append((
                nodeID: shifted.id,
                frame: frame,
                isRendered: true,
                zOrder: zOrder,
                renderedText: shifted.lastReportedRenderedText
            ))
        }

        guard !batch.isEmpty else { return }
        geometry.updateNodes(batch)
        syncTrackedGeometryCount()
        #if DEBUG
        if highlightedNodeID != nil {
            geometryRevision &+= 1
        }
        #endif
        notifyLayoutUpdated()
    }

    private func syncTrackedGeometryCount() {
        let next = geometry.trackedNodeCount
        if trackedGeometryCount != next {
            trackedGeometryCount = next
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

    /// Dispatches a programmatic scroll offset command to the matching `<ScrollView>` container.
    ///
    /// Non-finite coordinates are ignored; negative offsets are clamped to `0`.
    public func scrollTo(
        containerNodeID: FyreNodeID,
        x: Double,
        y: Double,
        animated: Bool = false
    ) {
        guard !isInvalidated, x.isFinite, y.isFinite else { return }
        nextScrollCommandID &+= 1
        if nextScrollCommandID == 0 { nextScrollCommandID = 1 }
        latestScrollCommand = FyreScrollCommand(
            id: nextScrollCommandID,
            target: .offset(containerNodeID: containerNodeID, x: max(0, x), y: max(0, y)),
            animated: animated
        )
    }

    /// Dispatches a programmatic `scrollIntoView` command to any ancestor `<ScrollView>` containing `nodeID`.
    public func scrollIntoView(
        nodeID: FyreNodeID,
        anchor: FyreScrollAnchor = .center,
        animated: Bool = false
    ) {
        guard !isInvalidated else { return }
        nextScrollCommandID &+= 1
        if nextScrollCommandID == 0 { nextScrollCommandID = 1 }
        latestScrollCommand = FyreScrollCommand(
            id: nextScrollCommandID,
            target: .node(nodeID: nodeID, anchor: anchor),
            animated: animated
        )
    }

    // MARK: - DevTools Node Highlighting (DEBUG only)

    #if DEBUG
    /// Highlights (or clears when `nil`) a node in the live `FyreView` overlay using
    /// its current `GeometrySnapshot` bounding box (mirrors CDP `Overlay.highlightNode`).
    public func setHighlightedNode(_ nodeID: FyreNodeID?, label: String? = nil) {
        highlightedNodeID = nodeID
        highlightLabel = nodeID == nil ? nil : label
        if nodeID != nil {
            geometryRevision &+= 1
        }
    }
    #endif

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
                FyreLoggers.dom.info("[\(category, privacy: .public)] \(message, privacy: .public)")
            case .warning:
                FyreLoggers.dom.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
            case .error:
                FyreLoggers.dom.error("[\(category, privacy: .public)] \(message, privacy: .public)")
            }
        }
        diagnosticsRevision &+= 1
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

    /// Clears ``lastNavigationError``, ``lastNavigationFailure``, and ``lastFailedNavigationURL``
    /// (for example, when the user dismisses an inline error banner).
    public func clearNavigationError() {
        lastNavigationError = nil
        lastFailedNavigationURL = nil
        lastNavigationFailure = nil
        if hasRenderedBody {
            if connectionState != .connected {
                connectionState = .connected
            }
        } else if case .error = connectionState {
            connectionState = .launch
        }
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

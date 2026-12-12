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
    #if DEBUG
    private static let maxConsoleDiagnostics = 20
    #endif

    private struct WeakSessionBox {
        weak var value: FyreTabSession?
    }

    /// The underlying engine host (real Crane engine or mock host).
    public let host: any FyreEngineHost

    /// Registry of exact case-sensitive SwiftUI views, modifiers, native functions, and capabilities.
    public let registry: FyreElementRegistry

    /// Shared parser for `style="..."` SwiftUI modifier chains backed by ``registry``.
    public let modifierParser: ModifierParser

    /// Bounded, off-main-actor image loader shared across all tabs of this engine.
    public let imageLoader: FyreImageLoader

    /// Process-scoped custom font registry for bundled and downloaded `@font-face` fonts.
    public let fontRegistry: FyreFontRegistry

    /// Coordinates `<input type="file">` requests with SwiftUI `.fileImporter` inside `FyreView`.
    public let filePickerCoordinator: FyreFilePickerCoordinator

    /// Per-origin live, disk-cached, and bundled VML §3.3 `<head>` lifecycle template store.
    public let lifecycleTemplates: FyreLifecycleTemplateStore

    /// Whether ``start()`` has successfully started the engine host.
    public private(set) var isStarted: Bool = false

    /// Latest live client platform/environment profile serialized into the
    /// RFC 9110 `Accept: text/swiftui+vml; ...` header.
    public private(set) var currentClientProfile: FyreClientProfile = .currentSystemDefault()

    @ObservationIgnored
    private var hasSyncedClientProfile: Bool = false

    @ObservationIgnored
    private var lastSentReachability: FyreReachabilityState?

    #if DEBUG
    /// Optional DevTools / MCP server configuration started automatically on ``start()``
    /// and stopped strictly before `host.shutdown()` on ``shutdown()``.
    public var devToolsOptions: FyreDevToolsOptions?

    /// Active DevTools / MCP connection endpoints when the server is running.
    public private(set) var activeDevToolsInfo: FyreDevToolsInfo?

    /// Recent `.error` console messages emitted by the engine, surfaced in the debug HUD.
    public private(set) var consoleDiagnostics: [FyreDebugDiagnostic] = []

    /// Monotonically incremented whenever ``consoleDiagnostics`` receives a new entry.
    public private(set) var consoleDiagnosticsRevision: UInt64 = 0

    @ObservationIgnored
    private var devToolsActiveOnHost: Bool = false
    #endif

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
    private var startTaskID: UInt64 = 0

    @ObservationIgnored
    private var shutdownTask: Task<Void, Never>?

    @ObservationIgnored
    private var shutdownTaskID: UInt64 = 0

    @ObservationIgnored
    private var maintenanceTask: Task<Void, Never>?

    @ObservationIgnored
    private var shutdownEpoch: UInt64 = 0

    @ObservationIgnored
    nonisolated(unsafe) private var delegateBridge: FyreHostDelegateBridge?

    @ObservationIgnored
    private let memoryPressureMonitor = FyreMemoryPressureMonitor()

    @ObservationIgnored
    private var fontLoadTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        host: any FyreEngineHost,
        registry: FyreElementRegistry = .standard(),
        imageLoader: FyreImageLoader? = nil,
        fontRegistry: FyreFontRegistry? = nil,
        filePickerCoordinator: FyreFilePickerCoordinator = FyreFilePickerCoordinator(),
        bundledLifecycleTemplates: FyreLifecycleTemplateSet? = nil,
        lifecycleTemplateStore: FyreLifecycleTemplateStore? = nil
    ) {
        self.host = host
        self.registry = registry
        self.modifierParser = ModifierParser(registry: registry)
        self.imageLoader = imageLoader ?? FyreImageLoader(
            fetcher: host.imageResourceFetcher ?? FyreDefaultImageFetcher()
        )
        self.fontRegistry = fontRegistry ?? FyreFontRegistry(
            fetcher: host.fontResourceFetcher ?? FyreDefaultFontFetcher()
        )
        self.filePickerCoordinator = filePickerCoordinator
        self.lifecycleTemplates = lifecycleTemplateStore ?? FyreLifecycleTemplateStore(
            bundledTemplates: bundledLifecycleTemplates ?? FyreLifecycleTemplateSet()
        )
        FyreClientProfile.warmTargetPlatformCache()

        let bridge = FyreHostDelegateBridge(engine: self)
        self.delegateBridge = bridge
        self.host.delegate = bridge
    }

    deinit {
        if let bridge = delegateBridge {
            let discarded = bridge.takeAndDiscardPendingEvents()
            let dialogIDs = discarded.compactMap { event -> UInt64? in
                if case .dialog(let request) = event { return request.id }
                return nil
            }
            if !dialogIDs.isEmpty {
                let host = self.host
                Task {
                    for requestID in dialogIDs {
                        await host.respondToDialog(requestID: requestID, response: .dismissed)
                    }
                }
            }
        }
    }

    // MARK: - Lifecycle

    /// Starts the engine host and registers all capabilities from ``registry``.
    ///
    /// Safe to call multiple times or concurrently; waits for any active ``shutdown()``
    /// to complete first, coalesces concurrent callers onto a single startup task, and
    /// subsequent calls after startup are no-ops.
    public func start() async throws {
        while let activeShutdown = shutdownTask {
            await activeShutdown.value
            if shutdownTask == activeShutdown {
                shutdownTask = nil
            }
            try Task.checkCancellation()
        }

        if isStarted {
            return
        }

        if let existingTask = startTask {
            try await existingTask.value
            return
        }

        let epoch = shutdownEpoch
        startTaskID &+= 1
        let thisStartID = startTaskID
        let task = Task { @MainActor [weak self] in
            defer {
                if let self, self.startTaskID == thisStartID {
                    self.startTask = nil
                }
            }
            guard let self else {
                throw CancellationError()
            }

            if self.host.delegate == nil, let delegateBridge = self.delegateBridge {
                self.host.delegate = delegateBridge
            }
            self.filePickerCoordinator.resetForRestart()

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

            await self.host.setDialectCapabilities(self.registry.makeDialectCapabilities())

            try Task.checkCancellation()
            guard self.shutdownEpoch == epoch else {
                throw CancellationError()
            }

            #if DEBUG
            if let options = self.devToolsOptions, options.enabled {
                do {
                    let info = try await self.host.startDevTools(options)
                    if Task.isCancelled || self.shutdownEpoch != epoch {
                        if info != nil {
                            await self.host.stopDevTools()
                        }
                        throw CancellationError()
                    }
                    if let info {
                        self.devToolsActiveOnHost = true
                        self.activeDevToolsInfo = info
                        Self.logDevToolsEndpoints(info)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    FyreDiagnostics.emit(
                        severity: .warning,
                        category: .bridge,
                        code: "FYRE-DEVTOOLS-001",
                        message: "Failed to start DevTools server on \(options.host):\(options.port): \(error.localizedDescription)",
                        hint: "Choose a different port or set port: 0 for an ephemeral DevTools port."
                    )
                }
            }
            #endif

            self.memoryPressureMonitor.start { [weak self] level in
                self?.handleMemoryPressure(level)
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
    /// Waits for any active ``shutdown()`` to finish, automatically calls ``start()``
    /// if the engine has not yet been started, buffers and drains events emitted during
    /// `host.createTab`, and cleans up (including dismissing buffered dialogs and closing
    /// the host tab in an uncancelled task) if cancelled or racing with ``shutdown()``.
    public func openTab(url: URL? = nil) async throws -> FyreTabSession {
        pruneDeadSessions()

        while let activeShutdown = shutdownTask {
            await activeShutdown.value
            if shutdownTask == activeShutdown {
                shutdownTask = nil
            }
            try Task.checkCancellation()
        }

        let epoch = shutdownEpoch

        if !isStarted {
            try await start()
        }

        if Task.isCancelled || shutdownEpoch != epoch || shutdownTask != nil {
            throw CancellationError()
        }

        inFlightOpenTabs += 1
        defer {
            inFlightOpenTabs -= 1
            if inFlightOpenTabs == 0 && !pendingEventsByTab.isEmpty {
                let leftovers = pendingEventsByTab
                pendingEventsByTab.removeAll()
                dismissDialogsInDroppedEvents(leftovers.values.flatMap { $0 })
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

        if Task.isCancelled || shutdownEpoch != epoch || shutdownTask != nil {
            let dropped = pendingEventsByTab.removeValue(forKey: tabID) ?? []
            let droppedDialogIDs = dropped.compactMap { event -> UInt64? in
                if case .dialog(let request) = event { return request.id }
                return nil
            }
            let host = self.host
            // Run cleanup in an uncancelled Task so host.closeTab and dialog dismissals
            // complete reliably even when the calling openTab() task is cancelled.
            let cleanupTask = Task {
                for requestID in droppedDialogIDs {
                    await host.respondToDialog(requestID: requestID, response: .dismissed)
                }
                await host.closeTab(tabID)
            }
            await cleanupTask.value
            throw CancellationError()
        }

        let session = FyreTabSession(id: tabID, engine: self, geometry: geometry)
        session.setInitialOrigin(for: url)
        sessions[tabID] = WeakSessionBox(value: session)

        if let bufferedEvents = pendingEventsByTab.removeValue(forKey: tabID) {
            for event in bufferedEvents {
                deliver(event, to: session)
            }
        }

        drainHostEvents()
        return session
    }

    /// Closes a single tab session, invalidates its pump/dialogs/watchdogs, awaits its
    /// outbound pump drain, dismisses any buffered dialogs, and closes the host tab.
    public func closeTab(_ session: FyreTabSession) async {
        pruneDeadSessions()
        guard let box = sessions[session.id], box.value === session else {
            session.invalidate()
            await session.awaitOutboundPumpDrained()
            return
        }
        sessions.removeValue(forKey: session.id)
        let dropped = pendingEventsByTab.removeValue(forKey: session.id) ?? []
        session.invalidate()
        await session.awaitOutboundPumpDrained()
        for event in dropped {
            if case .dialog(let request) = event {
                await host.respondToDialog(requestID: request.id, response: .dismissed)
            }
        }
        await host.closeTab(session.id)
    }

    /// Deterministically tears down the engine: marks `isStarted = false` synchronously,
    /// cancels and awaits any in-flight startup, dismisses dropped dialogs, invalidates
    /// and drains all live tabs, clears parser caches, and shuts down the underlying host.
    public func shutdown() async {
        if let existingShutdown = shutdownTask {
            await existingShutdown.value
            return
        }

        isStarted = false
        shutdownEpoch &+= 1
        lastSentReachability = nil
        memoryPressureMonitor.stop()

        let inFlightStart = startTask
        inFlightStart?.cancel()
        startTask = nil

        let pendingFontTasks = Array(fontLoadTasks.values)
        fontLoadTasks.removeAll()
        for fontTask in pendingFontTasks {
            fontTask.cancel()
        }

        let pendingMaintenance = maintenanceTask
        maintenanceTask = nil

        let openSessions = sessions.values.compactMap(\.value)
        sessions.removeAll()

        let droppedPending = pendingEventsByTab
        pendingEventsByTab.removeAll()

        let discardedFromBridge = delegateBridge?.takeAndDiscardPendingEvents() ?? []

        var droppedDialogIDs: [UInt64] = []
        for events in droppedPending.values {
            for event in events {
                if case .dialog(let request) = event {
                    droppedDialogIDs.append(request.id)
                }
            }
        }
        for event in discardedFromBridge {
            if case .dialog(let request) = event {
                droppedDialogIDs.append(request.id)
            }
        }

        for session in openSessions {
            session.invalidate()
        }

        shutdownTaskID &+= 1
        let thisShutdownID = shutdownTaskID
        let task = Task { @MainActor [weak self] in
            defer {
                if let self, self.shutdownTaskID == thisShutdownID {
                    self.shutdownTask = nil
                }
            }
            guard let self else { return }

            if let inFlightStart {
                _ = try? await inFlightStart.value
            }

            if let pendingMaintenance {
                await pendingMaintenance.value
            }

            for requestID in droppedDialogIDs {
                await self.host.respondToDialog(requestID: requestID, response: .dismissed)
            }

            for session in openSessions {
                await session.awaitOutboundPumpDrained()
                await self.host.closeTab(session.id)
            }

            self.modifierParser.clearCache()
            self.imageLoader.cancelAllAndClear()
            self.filePickerCoordinator.cancelAll()

            #if DEBUG
            // Stop DevTools/MCP links strictly before shutting down the engine host (GH #202).
            if self.devToolsActiveOnHost || self.activeDevToolsInfo != nil {
                await self.host.stopDevTools()
                self.activeDevToolsInfo = nil
                self.devToolsActiveOnHost = false
            }
            #endif

            await self.host.shutdown()
            self.isStarted = false
        }

        shutdownTask = task
        defer {
            if shutdownTask == task {
                shutdownTask = nil
            }
        }
        await task.value
    }

    // MARK: - Development Tooling (DEBUG only)

    #if DEBUG
    /// Starts the host's DevTools / MCP server on demand and logs its connection endpoints
    /// through Apple's unified logger (`dev.fyre.crane` / `devtools`).
    @discardableResult
    public func startDevTools(_ options: FyreDevToolsOptions = .standard) async throws -> FyreDevToolsInfo? {
        guard options.enabled else {
            await stopDevTools()
            return nil
        }
        if !isStarted {
            try await start()
        }
        let info = try await host.startDevTools(options)
        if let info {
            devToolsActiveOnHost = true
            activeDevToolsInfo = info
            Self.logDevToolsEndpoints(info)
        }
        return info
    }

    /// Stops any active DevTools / MCP server cleanly.
    public func stopDevTools() async {
        guard devToolsActiveOnHost || activeDevToolsInfo != nil else { return }
        await host.stopDevTools()
        activeDevToolsInfo = nil
        devToolsActiveOnHost = false
        FyreLoggers.devtools.info("Stopped Fyre DevTools server")
    }

    /// Clears engine-level console error diagnostics surfaced in the debug HUD.
    public func clearConsoleDiagnostics() {
        consoleDiagnostics.removeAll()
    }

    private static func logDevToolsEndpoints(_ info: FyreDevToolsInfo) {
        if let inspectorURL = info.inspectorURL {
            FyreLoggers.devtools.info("Fyre DevTools inspector listening at \(inspectorURL.absoluteString, privacy: .public)")
        } else if info.port > 0 {
            FyreLoggers.devtools.info("Fyre DevTools server listening on port \(info.port, privacy: .public)")
        }
        if let frontendURL = info.frontendURL {
            FyreLoggers.devtools.info("Fyre DevTools targets endpoint: \(frontendURL.absoluteString, privacy: .public)")
        }
        if let mcpURL = info.mcpURL {
            FyreLoggers.devtools.info("Fyre MCP server listening at \(mcpURL.absoluteString, privacy: .public)")
        }
    }
    #endif

    // MARK: - Environment & Memory Pressure

    /// Synchronizes user appearance and accessibility preferences with the host in strict FIFO order.
    public func setPreferences(_ preferences: FyreUserPreferences) {
        let host = self.host
        enqueueHostMaintenance {
            await host.setPreferences(preferences)
        }
    }

    /// Synchronizes the live client platform/environment profile (`Accept: text/swiftui+vml; ...`)
    /// with the host in strict FIFO order whenever runtime values (orientation, color scheme,
    /// size classes, Dynamic Type, locale, or visionOS spatial mode) change.
    public func setClientProfile(_ profile: FyreClientProfile) {
        if hasSyncedClientProfile && currentClientProfile == profile {
            return
        }
        hasSyncedClientProfile = true
        currentClientProfile = profile
        let host = self.host
        enqueueHostMaintenance {
            await host.setClientProfile(profile)
        }
    }

    /// Reports a live ``FyreReachabilitySnapshot`` to the host so Crane can update
    /// `navigator.onLine` and dispatch `window` `online`/`offline` events for PWAs.
    public func setNetworkReachability(_ snapshot: FyreReachabilitySnapshot) {
        let state = FyreReachabilityState(
            isConnected: snapshot.isConnected,
            isExpensive: snapshot.isExpensive,
            isConstrained: snapshot.isConstrained,
            interfaceKind: snapshot.interfaceKind.rawValue
        )
        setNetworkReachability(state)
    }

    /// Reports a ``FyreReachabilityState`` to the host in strict FIFO order,
    /// coalescing consecutive duplicate values.
    public func setNetworkReachability(_ state: FyreReachabilityState) {
        if lastSentReachability == state {
            return
        }
        lastSentReachability = state
        let host = self.host
        enqueueHostMaintenance {
            await host.setNetworkReachability(state)
        }
    }

    /// Flushes persistent storage and cookies to disk in strict FIFO order (e.g. on backgrounding).
    public func flushStorage() {
        let host = self.host
        enqueueHostMaintenance {
            await host.flushStorage()
        }
    }

    /// Responds to system memory pressure by clearing modifier and image caches, evicting
    /// all frozen navigation snapshots, shrinking node stores, and notifying the host in strict order.
    public func handleMemoryPressure(_ level: FyreMemoryPressureLevel) {
        modifierParser.clearCache()
        imageLoader.clearCache()
        pruneDeadSessions()
        for box in sessions.values {
            box.value?.handleMemoryPressure()
        }

        let host = self.host
        enqueueHostMaintenance {
            await host.notifyMemoryPressure(level)
        }
    }

    private func enqueueHostMaintenance(_ work: @escaping @Sendable () async -> Void) {
        let previous = maintenanceTask
        let next = Task {
            await previous?.value
            await work()
        }
        maintenanceTask = next
    }

    private func dismissDialogsInDroppedEvents(_ events: [FyreHostQueuedEvent]) {
        let dialogIDs = events.compactMap { event -> UInt64? in
            if case .dialog(let request) = event { return request.id }
            return nil
        }
        guard !dialogIDs.isEmpty else { return }
        let host = self.host
        Task {
            for requestID in dialogIDs {
                await host.respondToDialog(requestID: requestID, response: .dismissed)
            }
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

        case .navigationFailureRich(let tabID, _):
            routeTabEvent(event, tabID: tabID)

        case .connectionState(let tabID, _):
            routeTabEvent(event, tabID: tabID)

        case .console(let level, let message):
            logConsoleMessage(level: level, message: message)

        case .fontFace(let payload):
            handleHostFontFace(payload)
        }
    }

    private func handleHostFontFace(_ payload: FyreFontFacePayload) {
        let taskID = UUID()
        let registry = self.fontRegistry
        let task = Task { @MainActor [weak self] in
            defer {
                self?.fontLoadTasks.removeValue(forKey: taskID)
            }
            guard !Task.isCancelled else { return }
            do {
                _ = try await registry.registerFontFace(payload)
            } catch is CancellationError {
                return
            } catch {
                FyreLoggers.media.warning(
                    "Host @font-face '\(payload.descriptor.family, privacy: .public)' failed: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        fontLoadTasks[taskID] = task
    }

    func loadDeclarativeFontFace(
        _ descriptor: FyreFontFaceDescriptor,
        nodeID: FyreNodeID,
        session: FyreTabSession,
        emitLoadEvent: Bool,
        emitErrorEvent: Bool
    ) {
        let taskID = UUID()
        let registry = self.fontRegistry
        let task = Task { @MainActor [weak self, weak session] in
            defer {
                self?.fontLoadTasks.removeValue(forKey: taskID)
            }
            guard !Task.isCancelled else { return }
            do {
                let registered = try await registry.loadFont(descriptor)
                guard !Task.isCancelled, emitLoadEvent, let session else { return }
                let psName = registered.postScriptNames.first ?? ""
                if let jsonData = try? JSONSerialization.data(withJSONObject: [
                    "family": descriptor.family,
                    "postScriptName": psName,
                ]), let json = String(data: jsonData, encoding: .utf8) {
                    session.dispatchCustomEvent(nodeID, name: "load", detailJSON: json)
                }
            } catch is CancellationError {
                return
            } catch {
                guard emitErrorEvent, let session else { return }
                if let jsonData = try? JSONSerialization.data(withJSONObject: [
                    "family": descriptor.family,
                    "message": error.localizedDescription,
                ]), let json = String(data: jsonData, encoding: .utf8) {
                    session.dispatchCustomEvent(nodeID, name: "error", detailJSON: json)
                }
            }
        }
        fontLoadTasks[taskID] = task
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
            FyreLoggers.engine.debug("Ignoring host event for unknown or closed tab \(tabID)")
            if case .dialog(let request) = event {
                let host = self.host
                let requestID = request.id
                Task {
                    await host.respondToDialog(requestID: requestID, response: .dismissed)
                }
            }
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
        case .navigationFailureRich(_, let failure):
            session.receiveNavigationFailure(failure)
        case .connectionState(_, let state):
            session.receiveConnectionState(state)
        case .console, .fontFace:
            break
        }
    }

    private func logConsoleMessage(level: FyreConsoleLevel, message: String) {
        switch level {
        case .debug:
            FyreLoggers.console.debug("\(message, privacy: .public)")
        case .log, .info:
            FyreLoggers.console.info("\(message, privacy: .public)")
        case .warning:
            FyreLoggers.console.warning("\(message, privacy: .public)")
        case .error:
            FyreDiagnostics.emit(
                severity: .error,
                category: .console,
                code: "FYRE-CONSOLE-001",
                message: message,
                hint: "Inspect the JS/VML console or attach Chrome DevTools for the full stack trace."
            )
            #if DEBUG
            consoleDiagnosticsRevision &+= 1
            consoleDiagnostics.append(
                FyreDebugDiagnostic(
                    severity: .error,
                    code: "FYRE-CONSOLE-001",
                    category: FyreDiagnosticCategory.console.rawValue,
                    message: message,
                    hint: "Inspect the JS/VML console or attach Chrome DevTools for the full stack trace."
                )
            )
            if consoleDiagnostics.count > Self.maxConsoleDiagnostics {
                consoleDiagnostics.removeFirst(consoleDiagnostics.count - Self.maxConsoleDiagnostics)
            }
            #endif
        }
    }
}

// MARK: - Non-Retaining Sendable Delegate Bridge

private enum FyreHostQueuedEvent: Sendable {
    case commit(RenderCommit)
    case navigation(FyreNavigationEvent)
    case dialog(FyreDialogRequest)
    case console(level: FyreConsoleLevel, message: String)
    case navigationFailureRich(tabID: FyreTabID, failure: FyreNavigationFailure)
    case connectionState(tabID: FyreTabID, state: FyreConnectionState)
    case fontFace(FyreFontFacePayload)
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
        let failure = FyreNavigationFailure(url: url, message: errorDescription)
        enqueue(.navigationFailureRich(tabID: tabID, failure: failure))
    }

    func hostDidFailNavigation(tabID: FyreTabID, failure: FyreNavigationFailure) {
        enqueue(.navigationFailureRich(tabID: tabID, failure: failure))
    }

    func hostDidChangeConnectionState(tabID: FyreTabID, state: FyreConnectionState) {
        enqueue(.connectionState(tabID: tabID, state: state))
    }

    func hostDidDeclareFontFace(_ payload: FyreFontFacePayload) {
        enqueue(.fontFace(payload))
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

    func takeAndDiscardPendingEvents() -> [FyreHostQueuedEvent] {
        queue.withLock { state in
            let discarded = state.events
            state.events.removeAll(keepingCapacity: false)
            state.drainScheduled = false
            return discarded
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

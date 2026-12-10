import Foundation
import Observation
import os
import FyreBridge

/// A non-blocking diagnostic message surfaced for debugging in development builds.
public struct FyreDebugDiagnostic: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let category: String
    public let message: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: String,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.message = message
    }
}

/// Manages the reactive document store, layout geometry, navigation coordinator,
/// modal dialogs, and non-blocking event dispatch for a single browser tab.
@Observable
@MainActor
public final class FyreTabSession: Identifiable {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "TabSession")
    private static let maxDiagnostics = 20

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

    @ObservationIgnored
    private var layoutUpdatePending: Bool = false

    @ObservationIgnored
    private var pendingOutgoingSnapshot: FyreNodeSnapshot?

    public init(
        id: FyreTabID,
        engine: FyreEngine,
        geometry: GeometrySnapshot = GeometrySnapshot()
    ) {
        self.id = id
        self.engine = engine
        self.geometry = geometry
        self.store = FyreNodeStore(geometry: geometry)
        self.navigation = NavigationCoordinator()
        self.navigation.onUserPop = { [weak self] popCount in
            guard let self else { return }
            for _ in 0..<popCount {
                self.goBack()
            }
        }
        self.navigation.onUserDismissSheet = { [weak self] in
            self?.goBack()
        }
        self.navigation.onUserDismissFullScreenCover = { [weak self] in
            self?.goBack()
        }
    }

    // MARK: - Engine-Inbound Handlers

    func receiveCommit(_ commit: RenderCommit) {
        let containsReset = commit.ops.contains { op in
            if case .resetDocument = op { return true }
            return false
        }

        if containsReset, navigation.rootEntry != nil, let previousRoot = store.root {
            pendingOutgoingSnapshot = previousRoot.frozenSnapshot()
        } else if !containsReset {
            pendingOutgoingSnapshot = nil
        }

        let result = store.apply(commit)
        if case .sequenceGap(let expected, let received) = result {
            pendingOutgoingSnapshot = nil
            recordDiagnostic(
                "RenderCommit sequence gap: expected \(expected), received \(received)",
                category: "commit"
            )
            let host = engine.host
            let tabID = id
            Task {
                await host.requestResync(tabID: tabID)
            }
        }
    }

    func receiveNavigation(_ event: FyreNavigationEvent) {
        lastNavigationError = nil
        if let preResetSnapshot = pendingOutgoingSnapshot {
            pendingOutgoingSnapshot = nil
            navigation.handleNavigationEvent(event, outgoingSnapshot: preResetSnapshot)
        } else {
            navigation.handleNavigationEvent(event, currentRoot: store.root)
        }
    }

    func receiveDialog(_ request: FyreDialogRequest) {
        activeDialog = request
    }

    func receiveNavigationFailure(url: URL, errorDescription: String) {
        lastNavigationError = errorDescription
        recordDiagnostic(
            "Navigation failed for \(url.absoluteString): \(errorDescription)",
            category: "navigation"
        )
    }

    // MARK: - Non-Blocking Input & Control Dispatch

    /// Activates (clicks/taps) a node.
    public func activate(_ nodeID: FyreNodeID) {
        dispatchInput(.activate(nodeID: nodeID))
    }

    /// Dispatches a live form control edit and optimistically mirrors it on the node.
    public func editControl(_ nodeID: FyreNodeID, state: FyreControlState) {
        store.node(for: nodeID)?.controlState = state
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
            let message = "Invalid JSON detail payload for custom event '\(name)'"
            Self.logger.error("\(message, privacy: .public)")
            recordDiagnostic(message, category: "event")
            return
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: detail, options: [])
            let json = String(decoding: data, as: UTF8.self)
            dispatchCustomEvent(nodeID, name: name, detailJSON: json)
        } catch {
            let message = "Failed to serialize custom event '\(name)': \(error.localizedDescription)"
            Self.logger.error("\(message, privacy: .public)")
            recordDiagnostic(message, category: "event")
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
                node.attributes[attributeName] = value
            } else {
                node.attributes.removeValue(forKey: attributeName)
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
        Task {
            await host.navigate(tabID: tabID, url: url)
        }
    }

    /// Navigates one step back in this tab's session history.
    public func goBack() {
        let host = engine.host
        let tabID = id
        Task {
            await host.goBack(tabID: tabID)
        }
    }

    /// Navigates one step forward in this tab's session history.
    public func goForward() {
        let host = engine.host
        let tabID = id
        Task {
            await host.goForward(tabID: tabID)
        }
    }

    /// Reloads the current page in this tab.
    public func reload() {
        let host = engine.host
        let tabID = id
        Task {
            await host.reload(tabID: tabID)
        }
    }

    /// Delivers the user's response to ``activeDialog`` and clears the active prompt.
    public func respondToDialog(_ response: FyreDialogResponse) {
        guard let request = activeDialog else { return }
        activeDialog = nil

        let host = engine.host
        let requestID = request.id
        Task {
            await host.respondToDialog(requestID: requestID, response: response)
        }
    }

    // MARK: - Viewport, Visibility, CSS Env & Layout Coalescing

    /// Reports tab visibility changes to the engine host.
    public func setVisibility(_ visible: Bool) {
        let host = engine.host
        let tabID = id
        Task {
            await host.setVisibility(tabID: tabID, visible: visible)
        }
    }

    /// Updates both ``geometry`` and the engine host with new viewport metrics.
    public func setViewport(_ metrics: FyreViewportMetrics) {
        geometry.updateViewport(metrics)
        let host = engine.host
        let tabID = id
        Task {
            await host.setViewport(tabID: tabID, metrics: metrics)
        }
    }

    /// Reports CSS environment variables (safe areas, keyboard inset, dynamic type scale).
    public func setCSSEnv(_ env: FyreCSSEnv) {
        let host = engine.host
        let tabID = id
        Task {
            await host.setCSSEnv(tabID: tabID, env: env)
        }
    }

    /// Coalesces bursts of layout geometry updates into a single `notifyLayoutUpdated`
    /// notification per main-actor turn.
    public func notifyLayoutUpdated() {
        guard !layoutUpdatePending else { return }
        layoutUpdatePending = true

        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            self.layoutUpdatePending = false
            await self.engine.host.notifyLayoutUpdated(tabID: self.id)
        }
    }

    // MARK: - Diagnostics

    /// Records a diagnostic entry (capped at 20 entries) and logs it via `os.Logger`.
    public func recordDiagnostic(_ message: String, category: String = "general") {
        Self.logger.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
        debugDiagnostics.append(
            FyreDebugDiagnostic(category: category, message: message)
        )
        if debugDiagnostics.count > Self.maxDiagnostics {
            debugDiagnostics.removeFirst(debugDiagnostics.count - Self.maxDiagnostics)
        }
    }

    /// Clears all recorded debug diagnostics.
    public func clearDiagnostics() {
        debugDiagnostics.removeAll()
    }

    /// Clears ``lastNavigationError`` (for example, when the user dismisses an inline error banner).
    public func clearNavigationError() {
        lastNavigationError = nil
    }

    /// Schedules ``recordDiagnostic(_:category:)`` asynchronously on the main actor so
    /// callers inside a SwiftUI `View.body` never mutate `@Observable` state during a view update.
    public func scheduleDiagnostic(_ message: String, category: String = "resiliency") {
        Task { @MainActor [weak self] in
            self?.recordDiagnostic(message, category: category)
        }
    }

    // MARK: - Private Helpers

    private func dispatchInput(_ event: FyreInputEvent) {
        let host = engine.host
        let tabID = id
        Task {
            await host.dispatchInput(tabID: tabID, event: event)
        }
    }
}

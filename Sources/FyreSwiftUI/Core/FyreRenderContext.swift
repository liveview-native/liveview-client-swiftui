import Foundation
import os
import SwiftUI
import FyreBridge

/// Unified, non-trapping SwiftUI environment context for Fyre views and modifiers.
///
/// Unlike `@Environment(FyreTabSession.self)` (which traps with a fatal error if a view
/// is ever rendered outside a `FyreView` presentation hierarchy), `@Environment(\.fyreContext)`
/// always resolves to a valid value and safely degrades to `.detached` when absent.
public struct FyreRenderContext: @unchecked Sendable {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "Resiliency")

    /// The active tab session, if attached.
    public let session: FyreTabSession?

    /// The active engine, if attached.
    public let engine: FyreEngine?

    /// The active modifier parser, if attached.
    public let modifierParser: ModifierParser?

    /// The nearest enclosing `FyreNode`, if attached.
    public let node: FyreNode?

    /// The active matched-geometry namespace, if attached.
    public let namespace: Namespace.ID?

    /// Whether this rendering context is inside a frozen navigation snapshot (events disabled).
    public let isFrozenSnapshot: Bool

    /// Safe fallback context when a view or modifier is rendered outside a live `FyreView`.
    public static let detached = FyreRenderContext()

    private init() {
        self.session = nil
        self.engine = nil
        self.modifierParser = nil
        self.node = nil
        self.namespace = nil
        self.isFrozenSnapshot = false
    }

    @MainActor
    public init(
        session: FyreTabSession?,
        engine: FyreEngine? = nil,
        modifierParser: ModifierParser? = nil,
        node: FyreNode? = nil,
        namespace: Namespace.ID? = nil,
        isFrozenSnapshot: Bool = false
    ) {
        self.session = session
        self.engine = engine ?? session?.engine
        self.modifierParser = modifierParser ?? (engine ?? session?.engine)?.modifierParser
        self.node = node
        self.namespace = namespace
        self.isFrozenSnapshot = isFrozenSnapshot
    }

    /// Returns a copy of this context bound to `node`.
    @MainActor
    public func withNode(_ node: FyreNode) -> FyreRenderContext {
        FyreRenderContext(
            session: session,
            engine: engine,
            modifierParser: modifierParser,
            node: node,
            namespace: namespace,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    /// Returns a copy of this context bound to `namespace`.
    @MainActor
    public func withNamespace(_ namespace: Namespace.ID?) -> FyreRenderContext {
        FyreRenderContext(
            session: session,
            engine: engine,
            modifierParser: modifierParser,
            node: node,
            namespace: namespace,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    /// Returns a copy of this context with ``isFrozenSnapshot`` updated.
    @MainActor
    public func withFrozenSnapshot(_ isFrozenSnapshot: Bool) -> FyreRenderContext {
        FyreRenderContext(
            session: session,
            engine: engine,
            modifierParser: modifierParser,
            node: node,
            namespace: namespace,
            isFrozenSnapshot: isFrozenSnapshot
        )
    }

    /// Whether this context is connected to a live `FyreTabSession`.
    public var isAttached: Bool {
        session != nil
    }

    // MARK: - Safe Non-Trapping Dispatch Helpers

    @MainActor
    public func activate(_ nodeID: FyreNodeID) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored activate(\(nodeID)) in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-activate:\(nodeID)"
            )
            return
        }
        session.activate(nodeID)
    }

    @MainActor
    public func editControl(_ nodeID: FyreNodeID, state: FyreControlState) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored editControl(\(nodeID)) in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-edit:\(nodeID)"
            )
            return
        }
        session.editControl(nodeID, state: state)
    }

    @MainActor
    public func setFocus(_ nodeID: FyreNodeID?) {
        guard !isFrozenSnapshot else { return }
        session?.setFocus(nodeID)
    }

    @MainActor
    public func setHover(_ nodeID: FyreNodeID, isHovering: Bool) {
        guard !isFrozenSnapshot else { return }
        session?.setHover(nodeID, isHovering: isHovering)
    }

    @MainActor
    public func dispatchCustomEvent(_ nodeID: FyreNodeID, name: String, detailJSON: String? = nil) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored dispatchCustomEvent(\(nodeID), name: \"\(name)\") in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-custom-event:\(nodeID):\(name)"
            )
            return
        }
        session.dispatchCustomEvent(nodeID, name: name, detailJSON: detailJSON)
    }

    @MainActor
    public func dispatchCustomEvent(_ nodeID: FyreNodeID, name: String, detail: [String: Any]) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored dispatchCustomEvent(\(nodeID), name: \"\(name)\") in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-custom-event:\(nodeID):\(name)"
            )
            return
        }
        session.dispatchCustomEvent(nodeID, name: name, detail: detail)
    }

    @MainActor
    public func updateBinding(
        _ nodeID: FyreNodeID,
        attributeName: String,
        value: String?,
        eventName: String,
        detailJSON: String? = nil
    ) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored updateBinding(\(nodeID), attribute: \"\(attributeName)\") in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-update-binding:\(nodeID):\(attributeName)"
            )
            return
        }
        session.updateBinding(
            nodeID,
            attributeName: attributeName,
            value: value,
            eventName: eventName,
            detailJSON: detailJSON
        )
    }

    @MainActor
    public func navigate(to url: URL) {
        guard !isFrozenSnapshot else { return }
        guard let session else {
            FyreDiagnostics.emit(
                severity: .error,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Ignored navigate(to: \"\(url.absoluteString)\") in detached FyreRenderContext (no active FyreTabSession).",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "detached-navigate:\(url.absoluteString)"
            )
            return
        }
        session.navigate(to: url)
    }

    @MainActor
    public func recordDiagnostic(_ message: String, category: String = "resiliency") {
        if let session {
            session.recordDiagnostic(message, category: category)
        } else {
            Self.logger.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
        }
    }
}

extension EnvironmentValues {
    /// Unified, non-trapping Fyre rendering context (defaults to ``FyreRenderContext/detached``).
    @Entry public var fyreContext: FyreRenderContext = .detached

    /// Active visionOS spatial presentation mode (`.window`, `.volume`, `.immersive`)
    /// advertised in the live `Accept: text/swiftui+vml; spatial=...` header.
    @Entry public var fyreSpatialMode: FyreSpatialMode? = nil
}

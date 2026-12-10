import os
import SwiftUI
import FyreBridge

extension EnvironmentValues {
    @Entry public var fyreNamespace: Namespace.ID? = nil
    @Entry public var fyreIsFrozenSnapshot: Bool = false
}

extension View {
    /// Injects the full Fyre session environment (`FyreTabSession`, `FyreEngine`,
    /// `ModifierParser`, `fyreNamespace`, and unified non-trapping `fyreContext`)
    /// so presentation boundaries such as `NavigationStack` destinations, `.sheet`,
    /// `.fullScreenCover`, and `.popover` always have complete environment access across platforms.
    @MainActor
    func fyreSessionEnvironment(
        _ session: FyreTabSession,
        namespace: Namespace.ID? = nil
    ) -> some View {
        self
            .environment(session)
            .environment(session.engine)
            .environment(session.engine.modifierParser)
            .environment(\.fyreNamespace, namespace)
            .environment(\.fyreContext, FyreRenderContext(session: session, namespace: namespace))
    }
}

/// Renders a single ``FyreNode`` using the runtime ``FyreElementRegistry``,
/// applies `style="..."` SwiftUI modifiers, and reports live layout geometry
/// back to ``FyreTabSession/geometry``.
@MainActor
public struct NodeView: View {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "NodeView")

    /// Structural SwiftUI container tags whose layout traits (such as `Section` inside
    /// `Form`/`List`, `GridRow` inside `Grid`, transparent `Group`, or `NamespaceContext`)
    /// must not be wrapped in layout-measuring geometry modifiers. Concrete child views
    /// inside them still report geometry.
    private static let structuralContainerTags: Set<String> = [
        "Section", "Group", "GridRow",
        "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu",
        "TableRow", "TableColumn", "NamespaceContext",
    ]

    public let node: FyreNode

    @Environment(FyreEngine.self) private var engine: FyreEngine?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    public init(node: FyreNode) {
        self.node = node
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeEngine: FyreEngine? {
        engine ?? fyreContext.engine ?? activeSession?.engine
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeEngine?.modifierParser
    }

    private var nodeContext: FyreRenderContext {
        if fyreContext.isAttached {
            return fyreContext.withNode(node)
        }
        return FyreRenderContext(
            session: activeSession,
            engine: activeEngine,
            modifierParser: activeModifierParser,
            node: node,
            namespace: fyreContext.namespace
        )
    }

    public var body: some View {
        switch node.kind {
        case .element:
            elementBody
        case .text:
            textBody
        case .document, .documentFragment, .documentType:
            node.childrenViews()
        case .comment, .template:
            EmptyView()
        }
    }

    @ViewBuilder
    private var elementBody: some View {
        switch node.tagName {
        case "head", "script", "style":
            EmptyView()
        default:
            if let explicitID = node.explicitID, !explicitID.isEmpty {
                trackedElementView.id(explicitID)
            } else {
                trackedElementView
            }
        }
    }

    @ViewBuilder
    private var trackedElementView: some View {
        if isFrozenSnapshot || Self.structuralContainerTags.contains(node.tagName) {
            resolvedElementView
        } else {
            resolvedElementView
                .modifier(
                    NodeGeometryTrackingModifier(
                        node: node,
                        session: activeSession,
                        tracksText: false
                    )
                )
        }
    }

    @ViewBuilder
    private var resolvedElementView: some View {
        let boundContext = nodeContext
        if let registry = activeEngine?.registry {
            let renderResult = registry.renderViewResult(for: node, onError: { error in
                FyreDiagnostics.emit(
                    severity: .error,
                    category: .view,
                    code: "FYRE-VIEW-001",
                    message: "View builder for '<\(node.tagName)>' threw an error: \(error.localizedDescription) — falling back to rendering children.",
                    hint: "Inspect the registered view builder for '<\(node.tagName)>' and validate required attributes before throwing.",
                    node: node,
                    session: activeSession,
                    dedupeKey: "view-error:\(node.id):\(node.tagName)",
                    deferSessionRecord: true
                )
            })

            switch renderResult {
            case .rendered(let rendered):
                if !registry.isContextSpecificModifierView(node.tagName),
                   let style = node.style,
                   !style.isEmpty,
                   let parser = activeModifierParser
                {
                    let parsed = parser.parse(style)
                    let _ = reportModifierIssuesIfNeeded(parsed, style: style)
                    // Apply style modifiers INSIDE .environment(node) / .environment(\.fyreContext, ...)
                    // so node-aware modifiers (OnAppear, Sheet, Alert, Gesture, $binding, etc.)
                    // always resolve this node rather than its parent.
                    rendered
                        .modifier(parsed.allAsViewModifiers)
                        .disabled(node.isDisabled)
                        .environment(node)
                        .environment(\.fyreContext, boundContext)
                } else {
                    rendered
                        .disabled(node.isDisabled)
                        .environment(node)
                        .environment(\.fyreContext, boundContext)
                }

            case .failedFallback(let fallbackView):
                // Do not distribute `node.style` across every child inside the fallback Group.
                fallbackView
                    .disabled(node.isDisabled)
                    .environment(node)
                    .environment(\.fyreContext, boundContext)

            case .unknown:
                unknownElementFallback(boundContext: boundContext)
            }
        } else {
            unknownElementFallback(boundContext: boundContext)
        }
    }

    private func reportModifierIssuesIfNeeded(_ parsed: ParsedModifierCollection, style: String) {
        guard FyreDiagnostics.minimumSeverity <= .warning, parsed.hasIssues else {
            return
        }
        FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: activeSession)
    }

    @ViewBuilder
    private func unknownElementFallback(boundContext: FyreRenderContext) -> some View {
        let _ = emitUnknownTagDiagnostic()
        SwiftUI.Group {
            node.childrenViews()
        }
        .disabled(node.isDisabled)
        .environment(node)
        .environment(\.fyreContext, boundContext)
    }

    private func emitUnknownTagDiagnostic() {
        guard FyreDiagnostics.minimumSeverity <= .warning else { return }

        guard let registry = activeEngine?.registry else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "Cannot resolve '<\(node.tagName)>' because FyreEngine is missing from SwiftUI environment — rendering children fallback.",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                session: activeSession,
                dedupeKey: "missing-engine:\(node.id):\(node.tagName)",
                deferSessionRecord: true
            )
            return
        }

        if let suggestion = registry.suggestedViewTag(for: node.tagName) {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .tag,
                code: "FYRE-TAG-002",
                message: "Unsupported tag '<\(node.tagName)>' (VML tags are strictly case-sensitive). Did you mean '<\(suggestion)>'? Rendering children fallback.",
                hint: "Rename '<\(node.tagName)>' to '<\(suggestion)>' in your VML template.",
                node: node,
                session: activeSession,
                dedupeKey: "tag-case:\(node.id):\(node.tagName)",
                deferSessionRecord: true
            )
        } else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .tag,
                code: "FYRE-TAG-001",
                message: "Unsupported element '<\(node.tagName)>' is not registered in FyreElementRegistry — rendering children fallback.",
                hint: "Check spelling, verify OS/platform support, or register it via engine.registry.registerView(\"\(node.tagName)\") { ... }.",
                node: node,
                session: activeSession,
                dedupeKey: "tag-unknown:\(node.id):\(node.tagName)",
                deferSessionRecord: true
            )
        }
    }

    @ViewBuilder
    private var textBody: some View {
        if !node.textValue.allSatisfy({ $0.isWhitespace || $0.isNewline }) {
            if isFrozenSnapshot {
                SwiftUI.Text(node.textValue)
                    .environment(node)
                    .environment(\.fyreContext, nodeContext)
            } else {
                SwiftUI.Text(node.textValue)
                    .environment(node)
                    .environment(\.fyreContext, nodeContext)
                    .modifier(
                        NodeGeometryTrackingModifier(
                            node: node,
                            session: activeSession,
                            tracksText: true
                        )
                    )
            }
        }
    }
}

/// Inner geometry-tracking modifier instantiated only for live, non-structural nodes so
/// frozen snapshots and structural containers incur zero per-node `@State` allocation.
@MainActor
private struct NodeGeometryTrackingModifier: ViewModifier {
    let node: FyreNode
    let session: FyreTabSession?
    let tracksText: Bool

    /// Non-observable box holding the last reported frame and unique ownership token
    /// so updating it inside `.onGeometryChange` never triggers a redundant SwiftUI
    /// body invalidation and stale `.onDisappear` callbacks cannot clobber a newer live view.
    @MainActor
    private final class RenderStateBox {
        private static var nextOwnerID: UInt64 = 0

        let ownerID: UInt64
        var lastFrame: FyreRect = .zero
        var lastNodeID: FyreNodeID = 0
        var lastReportedSequence: UInt64 = 0
        var hasReportedFrame: Bool = false
        var isDisappeared: Bool = false

        init() {
            Self.nextOwnerID &+= 1
            if Self.nextOwnerID == 0 {
                Self.nextOwnerID = 1
            }
            self.ownerID = Self.nextOwnerID
        }
    }

    @State private var stateBox = RenderStateBox()

    func body(content: Content) -> some View {
        if tracksText {
            trackedBase(content)
                .onChange(of: node.textValue) { _, newText in
                    guard let session,
                          session.store.node(for: node.id) === node,
                          !stateBox.isDisappeared,
                          stateBox.hasReportedFrame,
                          stateBox.lastFrame.width > 0 || stateBox.lastFrame.height > 0
                    else {
                        return
                    }
                    node.activeGeometryOwnerID = stateBox.ownerID
                    session.geometry.updateNode(
                        node.id,
                        frame: stateBox.lastFrame,
                        isRendered: true,
                        renderedText: newText
                    )
                    session.notifyLayoutUpdated()
                }
        } else {
            trackedBase(content)
        }
    }

    private func reportCurrentFrame(_ rect: FyreRect, force: Bool = false) {
        guard let session,
              session.store.node(for: node.id) === node
        else {
            return
        }
        let currentSeq = session.store.lastSequence
        let missingFromSnapshot = !session.geometry.isRendered(node.id)
        let ownerChanged = node.activeGeometryOwnerID != stateBox.ownerID
        guard force
            || !stateBox.hasReportedFrame
            || stateBox.isDisappeared
            || stateBox.lastNodeID != node.id
            || missingFromSnapshot
            || ownerChanged
            || rect != stateBox.lastFrame
        else {
            return
        }
        stateBox.hasReportedFrame = true
        stateBox.isDisappeared = false
        stateBox.lastNodeID = node.id
        stateBox.lastReportedSequence = currentSeq
        stateBox.lastFrame = rect
        node.activeGeometryOwnerID = stateBox.ownerID
        session.geometry.updateNode(
            node.id,
            frame: rect,
            isRendered: true,
            renderedText: tracksText ? node.textValue : nil
        )
        session.notifyLayoutUpdated()
    }

    private func trackedBase(_ content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                guard let rect = Self.sanitizedRect(from: newFrame) else {
                    return
                }
                reportCurrentFrame(rect)
            }
            .onAppear {
                guard stateBox.isDisappeared else { return }
                stateBox.isDisappeared = false
                if stateBox.hasReportedFrame {
                    reportCurrentFrame(stateBox.lastFrame, force: true)
                }
            }
            .onChange(of: node.id) { _, _ in
                if stateBox.hasReportedFrame && !stateBox.isDisappeared {
                    reportCurrentFrame(stateBox.lastFrame, force: true)
                }
            }
            .onDisappear {
                stateBox.isDisappeared = true
                guard let session,
                      session.store.node(for: node.id) === node,
                      node.activeGeometryOwnerID == stateBox.ownerID
                else {
                    return
                }
                session.geometry.updateNode(
                    node.id,
                    frame: stateBox.lastFrame,
                    isRendered: false,
                    renderedText: nil
                )
            }
    }

    private static func sanitizedRect(from frame: CGRect) -> FyreRect? {
        let x = Double(frame.origin.x)
        let y = Double(frame.origin.y)
        let width = Double(frame.size.width)
        let height = Double(frame.size.height)
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite else {
            return nil
        }
        return FyreRect(
            x: x,
            y: y,
            width: max(0, width),
            height: max(0, height)
        )
    }
}

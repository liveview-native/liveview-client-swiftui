import os
import SwiftUI
import FyreBridge

extension EnvironmentValues {
    @Entry public var fyreNamespace: Namespace.ID? = nil
    @Entry public var fyreIsFrozenSnapshot: Bool = false
    @Entry public var fyreZOrder: Int = 0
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
        "TableRow", "TableColumn", "NamespaceContext", "FontFace",
        "vml", "body", "head", "link", "meta", "title",
    ]

    private static let nonVisualDocumentTags: Set<String> = [
        "head", "link", "meta", "title", "script", "style",
    ]

    public let node: FyreNode

    @Environment(FyreEngine.self) private var engine: FyreEngine?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @Environment(\.fyreZOrder) private var parentZOrder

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
            return fyreContext.withNode(node).withFrozenSnapshot(isFrozenSnapshot)
        }
        return FyreRenderContext(
            session: activeSession,
            engine: activeEngine,
            modifierParser: activeModifierParser,
            node: node,
            namespace: fyreContext.namespace,
            isFrozenSnapshot: isFrozenSnapshot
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
        case "head", "link", "meta", "title", "script", "style":
            EmptyView()
        case "vml":
            if let bodyNode = node.children.first(where: { $0.kind == .element && $0.tagName == "body" }) {
                NodeView(node: bodyNode)
            } else {
                let renderable = node.renderableNonTemplateChildren().filter { child in
                    !(child.kind == .element && Self.nonVisualDocumentTags.contains(child.tagName))
                }
                ForEach(FyreNode.disambiguatedChildren(renderable)) { item in
                    NodeView(node: item.node)
                }
            }
        case "body":
            if let explicitID = node.explicitID, !explicitID.isEmpty {
                node.childrenViews()
                    .environment(\.fyreStackAxis, nil)
                    .id(explicitID)
            } else {
                node.childrenViews()
                    .environment(\.fyreStackAxis, nil)
            }
        case "NavigationStack":
            // Never wrap <NavigationStack> in `.id(explicitID)` — toggling or changing
            // its `id` attribute would tear down SwiftUI's NavigationStack state.
            trackedElementView
        default:
            if let explicitID = node.explicitID, !explicitID.isEmpty {
                trackedElementView.id(explicitID)
            } else {
                trackedElementView
            }
        }
    }

    private func resolveElementStyleAndZOrder(
        registry: FyreElementRegistry
    ) -> (modifierCollection: ModifierCollection, zOrderBase: Int) {
        let isContextSpecific = registry.isContextSpecificModifierView(node.tagName)
        guard node.hasEffectiveStyle, let parser = activeModifierParser else {
            return (.empty, parentZOrder)
        }

        if isContextSpecific {
            // Context-specific views (Text, Image, Shape) apply their own modifiers,
            // so only inspect cached parsed modifiers when `zIndex` appears in effective styles.
            let mayContainZIndex = node.resolvedStyleStatements?.contains(where: { $0.contains("zIndex") })
                ?? (node.style?.contains("zIndex") ?? false)
            guard mayContainZIndex else {
                return (.empty, parentZOrder)
            }
            let parsed = parser.parse(for: node)
            let zOffset = Self.explicitZIndex(in: parsed).map(Self.zIndexOffset(from:)) ?? 0
            return (.empty, Self.saturatingAdd(parentZOrder, zOffset))
        }

        let parsed = parser.parse(for: node)
        if parsed.hasIssues {
            reportModifierIssuesIfNeeded(parsed, style: node.effectiveStyleDescription)
        }
        let zOffset = Self.explicitZIndex(in: parsed).map(Self.zIndexOffset(from:)) ?? 0
        return (parsed.allAsViewModifiers, Self.saturatingAdd(parentZOrder, zOffset))
    }

    private static func explicitZIndex(in parsed: ParsedModifierCollection) -> Double? {
        var resolved: Double?
        for entry in parsed.allAsViewModifiers.modifiers {
            if case .zIndex(let value) = entry.modifier as? ZIndexModifier, value.isFinite {
                resolved = value
            }
        }
        return resolved
    }

    private static func zIndexOffset(from explicitZIndex: Double) -> Int {
        guard explicitZIndex.isFinite else { return 0 }
        // Quantize to 0.01 precision clamped to [-1_000, +1_000] * 16_384 = [-1_638_400_000, +1_638_400_000],
        // preserving distinct sub-integer zIndex ordering and fitting safely inside 32-bit Int (watchOS).
        let clamped = min(max(explicitZIndex, -1_000.0), 1_000.0)
        let quantized = Int((clamped * 100.0).rounded())
        return quantized * 16_384
    }

    private static func saturatingAdd(_ a: Int, _ b: Int) -> Int {
        let (sum, overflow) = a.addingReportingOverflow(b)
        if overflow {
            return b >= 0 ? Int.max : Int.min
        }
        return sum
    }

    @ViewBuilder
    private var trackedElementView: some View {
        let isStructural = Self.structuralContainerTags.contains(node.tagName)
        if let registry = activeEngine?.registry {
            let styleAndZOrder = resolveElementStyleAndZOrder(registry: registry)
            let content = resolvedElementView(
                registry: registry,
                modifierCollection: styleAndZOrder.modifierCollection,
                zOrderBase: styleAndZOrder.zOrderBase
            )
            .modifier(
                FyreAccessibilityBridgeModifier(
                    node: node,
                    isFrozenSnapshot: isFrozenSnapshot,
                    isStructuralContainer: isStructural
                )
            )
            if isFrozenSnapshot || isStructural {
                content
            } else {
                content
                    .modifier(
                        NodeGeometryTrackingModifier(
                            node: node,
                            session: activeSession,
                            tracksText: false,
                            zOrderBase: styleAndZOrder.zOrderBase
                        )
                    )
            }
        } else {
            let content = unknownElementFallback(boundContext: nodeContext)
                .modifier(
                    FyreAccessibilityBridgeModifier(
                        node: node,
                        isFrozenSnapshot: isFrozenSnapshot,
                        isStructuralContainer: isStructural
                    )
                )
            if isFrozenSnapshot || isStructural {
                content
            } else {
                content
                    .modifier(
                        NodeGeometryTrackingModifier(
                            node: node,
                            session: activeSession,
                            tracksText: false,
                            zOrderBase: parentZOrder
                        )
                    )
            }
        }
    }

    @ViewBuilder
    private func resolvedElementView(
        registry: FyreElementRegistry,
        modifierCollection: ModifierCollection,
        zOrderBase: Int
    ) -> some View {
        let boundContext = nodeContext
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
            // Always apply `.modifier(modifierCollection)` on the same structural branch so
            // toggling `style=""` <-> `style="opacity(0.5)"` never flips `_ConditionalContent`
            // and destroys descendant SwiftUI `@State` / focus / IME drafts.
            // Apply style modifiers INSIDE `.environment(node)` / `.environment(\.fyreContext, ...)`
            // so node-aware modifiers always resolve this node rather than its parent.
            rendered
                .modifier(modifierCollection)
                .disabled(node.isDisabled)
                .environment(node)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreZOrder, zOrderBase)

        case .failedFallback(let fallbackView):
            // Do not distribute `node.style` across every child inside the fallback Group.
            fallbackView
                .disabled(node.isDisabled)
                .environment(node)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreZOrder, zOrderBase)

        case .unknown:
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
                            tracksText: true,
                            zOrderBase: parentZOrder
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
    let zOrderBase: Int

    /// Non-observable box holding the last reported frame, node identity, and unique
    /// ownership token so updating it inside `.onGeometryChange` never triggers a redundant
    /// SwiftUI body invalidation and stale `.onDisappear` callbacks cannot clobber a newer live view.
    @MainActor
    private final class RenderStateBox {
        private static var nextOwnerID: UInt64 = 0

        let ownerID: UInt64
        var lastFrame: FyreRect = .zero
        var lastNodeID: FyreNodeID = 0
        var lastInstanceID: UInt64 = 0
        var lastZOrderBase: Int = 0
        weak var lastNode: FyreNode?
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

    // Lazily allocated on first lifecycle/geometry callback so SwiftUI body passes do not
    // construct throwaway RenderStateBox instances on every evaluation.
    @State private var stateBox: RenderStateBox?

    private func resolvedStateBox() -> RenderStateBox {
        if let existing = stateBox {
            return existing
        }
        let created = RenderStateBox()
        stateBox = created
        return created
    }

    func body(content: Content) -> some View {
        if tracksText {
            trackedBase(content)
                .onChange(of: node.textValue) { _, newText in
                    let box = resolvedStateBox()
                    guard let session,
                          session.store.node(for: node.id) === node,
                          !box.isDisappeared,
                          box.hasReportedFrame,
                          box.lastFrame.width > 0 || box.lastFrame.height > 0
                    else {
                        return
                    }
                    node.activeGeometryOwnerID = box.ownerID
                    session.enqueueGeometryUpdate(
                        node: node,
                        frame: box.lastFrame,
                        isRendered: true,
                        zOrderBase: zOrderBase,
                        renderedText: newText
                    )
                }
        } else {
            trackedBase(content)
        }
    }

    private func reportCurrentFrame(_ rect: FyreRect, box: RenderStateBox, force: Bool = false) {
        guard let session,
              session.store.node(for: node.id) === node,
              !box.isDisappeared
        else {
            return
        }
        let sameNodeInstance = box.lastInstanceID == node.instanceID && box.lastNodeID == node.id
        let ownerMatches = node.activeGeometryOwnerID == box.ownerID
        // Short-circuit unchanged frames before touching GeometrySnapshot locks.
        if !force
            && box.hasReportedFrame
            && sameNodeInstance
            && ownerMatches
            && rect == box.lastFrame
            && zOrderBase == box.lastZOrderBase
        {
            return
        }
        box.hasReportedFrame = true
        box.lastNodeID = node.id
        box.lastInstanceID = node.instanceID
        box.lastNode = node
        box.lastFrame = rect
        box.lastZOrderBase = zOrderBase
        node.activeGeometryOwnerID = box.ownerID
        session.enqueueGeometryUpdate(
            node: node,
            frame: rect,
            isRendered: true,
            zOrderBase: zOrderBase,
            renderedText: tracksText ? node.textValue : nil
        )
    }

    private func trackedBase(_ content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { newFrame in
                guard let rect = Self.sanitizedRect(from: newFrame) else {
                    return
                }
                let box = resolvedStateBox()
                if box.isDisappeared {
                    // Cache latest frame for future `.onAppear` without resurrecting
                    // an offscreen or disappearing view as `isRendered: true`.
                    box.lastFrame = rect
                    box.hasReportedFrame = true
                    return
                }
                reportCurrentFrame(rect, box: box)
            }
            .onAppear {
                let box = resolvedStateBox()
                let wasDisappeared = box.isDisappeared
                box.isDisappeared = false
                if box.hasReportedFrame && (wasDisappeared || box.lastInstanceID != node.instanceID) {
                    reportCurrentFrame(box.lastFrame, box: box, force: true)
                }
            }
            .onChange(of: node.instanceID) { _, _ in
                let box = resolvedStateBox()
                if let previousNode = box.lastNode,
                   previousNode !== node,
                   previousNode.activeGeometryOwnerID == box.ownerID,
                   let session,
                   session.store.node(for: previousNode.id) === previousNode
                {
                    session.enqueueGeometryUpdate(
                        node: previousNode,
                        frame: box.lastFrame,
                        isRendered: false,
                        zOrderBase: box.lastZOrderBase,
                        renderedText: nil
                    )
                }
                if box.hasReportedFrame && !box.isDisappeared {
                    reportCurrentFrame(box.lastFrame, box: box, force: true)
                } else {
                    box.lastNode = node
                    box.lastNodeID = node.id
                    box.lastInstanceID = node.instanceID
                }
            }
            .onChange(of: zOrderBase) { _, _ in
                let box = resolvedStateBox()
                if box.hasReportedFrame && !box.isDisappeared {
                    reportCurrentFrame(box.lastFrame, box: box, force: true)
                }
            }
            .onDisappear {
                let box = resolvedStateBox()
                box.isDisappeared = true
                guard let session,
                      session.store.node(for: node.id) === node,
                      node.activeGeometryOwnerID == box.ownerID
                else {
                    return
                }
                session.enqueueGeometryUpdate(
                    node: node,
                    frame: box.lastFrame,
                    isRendered: false,
                    zOrderBase: box.lastZOrderBase,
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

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
    /// `Form`/`List`, `GridRow` inside `Grid`, or transparent `Group`) must not be wrapped
    /// in layout-measuring geometry modifiers. Concrete child views inside them still report geometry.
    private static let structuralContainerTags: Set<String> = [
        "Section", "Group", "GridRow",
        "ToolbarItem", "ToolbarItemGroup", "ToolbarTitleMenu",
        "TableRow", "TableColumn",
    ]

    public let node: FyreNode

    @Environment(FyreEngine.self) private var engine: FyreEngine?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    /// Non-observable box holding the last reported frame and deduplicated diagnostic
    /// keys so updating them inside `.onGeometryChange` or `body` never triggers a
    /// redundant SwiftUI view-body invalidation.
    private final class RenderStateBox {
        var lastFrame: FyreRect = .zero
        var reportedDiagnostics: Set<String> = []
    }

    @State private var stateBox = RenderStateBox()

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
            if isFrozenSnapshot || Self.structuralContainerTags.contains(node.tagName) {
                resolvedElementView
            } else {
                resolvedElementView
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { newFrame in
                        guard let rect = Self.sanitizedRect(from: newFrame) else { return }
                        stateBox.lastFrame = rect
                        activeSession?.geometry.updateNode(
                            node.id,
                            frame: rect,
                            isRendered: true,
                            renderedText: nil
                        )
                        activeSession?.notifyLayoutUpdated()
                    }
                    .onDisappear {
                        activeSession?.geometry.updateNode(
                            node.id,
                            frame: stateBox.lastFrame,
                            isRendered: false,
                            renderedText: nil
                        )
                    }
            }
        }
    }

    @ViewBuilder
    private var resolvedElementView: some View {
        let boundContext = nodeContext
        if let registry = activeEngine?.registry,
           let rendered = registry.renderView(for: node, onError: { error in
               reportDiagnosticOnce(
                   key: "view-error:\(node.id):\(node.tagName)",
                   message: "<\(node.tagName)> failed to render: \(error.localizedDescription)",
                   category: "view"
               )
           })
        {
            if !registry.isContextSpecificModifierView(node.tagName),
               let style = node.style,
               !style.isEmpty,
               let parser = activeModifierParser
            {
                let parsed = parser.parse(style)
                let _ = reportUnresolvedModifiers(parsed, for: style)
                rendered
                    .environment(node)
                    .environment(\.fyreContext, boundContext)
                    .modifier(parsed.allAsViewModifiers)
            } else {
                rendered
                    .environment(node)
                    .environment(\.fyreContext, boundContext)
            }
        } else {
            unknownElementFallback(boundContext: boundContext)
        }
    }

    @ViewBuilder
    private func unknownElementFallback(boundContext: FyreRenderContext) -> some View {
        let _ = Self.logger.debug("Unknown element tag '\(node.tagName, privacy: .public)'; rendering children fallback")
        SwiftUI.Group {
            node.childrenViews()
        }
        .environment(node)
        .environment(\.fyreContext, boundContext)
    }

    @ViewBuilder
    private var textBody: some View {
        if !node.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if isFrozenSnapshot {
                SwiftUI.Text(node.textValue)
                    .environment(node)
                    .environment(\.fyreContext, nodeContext)
            } else {
                SwiftUI.Text(node.textValue)
                    .environment(node)
                    .environment(\.fyreContext, nodeContext)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { newFrame in
                        guard let rect = Self.sanitizedRect(from: newFrame) else { return }
                        stateBox.lastFrame = rect
                        activeSession?.geometry.updateNode(
                            node.id,
                            frame: rect,
                            isRendered: true,
                            renderedText: node.textValue
                        )
                        activeSession?.notifyLayoutUpdated()
                    }
                    .onDisappear {
                        activeSession?.geometry.updateNode(
                            node.id,
                            frame: stateBox.lastFrame,
                            isRendered: false,
                            renderedText: nil
                        )
                    }
            }
        }
    }

    private func reportUnresolvedModifiers(_ parsed: ParsedModifierCollection, for style: String) {
        let unresolved = parsed.unresolvedModifierNames
        guard !unresolved.isEmpty else { return }
        let joined = unresolved.joined(separator: ", ")
        reportDiagnosticOnce(
            key: "style:\(node.id):\(style)",
            message: "Skipped unsupported modifier(s) on <\(node.tagName)>: \(joined)",
            category: "modifier"
        )
    }

    private func reportDiagnosticOnce(key: String, message: String, category: String) {
        guard stateBox.reportedDiagnostics.insert(key).inserted else { return }
        if stateBox.reportedDiagnostics.count > 64 {
            stateBox.reportedDiagnostics.removeAll(keepingCapacity: true)
            stateBox.reportedDiagnostics.insert(key)
        }
        activeSession?.scheduleDiagnostic(message, category: category)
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

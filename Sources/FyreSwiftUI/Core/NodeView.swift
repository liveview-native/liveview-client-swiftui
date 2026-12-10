import os
import SwiftUI
import FyreBridge

extension EnvironmentValues {
    @Entry public var fyreNamespace: Namespace.ID? = nil
}

extension View {
    /// Injects the full Fyre session environment (`FyreTabSession`, `FyreEngine`,
    /// `ModifierParser`, and optional `fyreNamespace`) so presentation boundaries
    /// such as `NavigationStack` destinations, `.sheet`, `.fullScreenCover`, and
    /// `.popover` always have complete environment access across platforms.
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

    @Environment(FyreEngine.self) private var engine
    @Environment(FyreTabSession.self) private var session
    @Environment(ModifierParser.self) private var modifierParser

    /// Non-observable box holding the last reported frame for `.onDisappear`
    /// so updating it inside `.onGeometryChange` never triggers a redundant
    /// SwiftUI view-body invalidation.
    private final class GeometryFrameBox {
        var lastFrame: FyreRect = .zero
    }

    @State private var frameBox = GeometryFrameBox()

    public init(node: FyreNode) {
        self.node = node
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
            if Self.structuralContainerTags.contains(node.tagName) {
                resolvedElementView
            } else {
                resolvedElementView
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { newFrame in
                        let rect = FyreRect(
                            x: Double(newFrame.origin.x),
                            y: Double(newFrame.origin.y),
                            width: Double(newFrame.size.width),
                            height: Double(newFrame.size.height)
                        )
                        frameBox.lastFrame = rect
                        session.geometry.updateNode(
                            node.id,
                            frame: rect,
                            isRendered: true,
                            renderedText: nil
                        )
                        session.notifyLayoutUpdated()
                    }
                    .onDisappear {
                        session.geometry.updateNode(
                            node.id,
                            frame: frameBox.lastFrame,
                            isRendered: false,
                            renderedText: nil
                        )
                    }
            }
        }
    }

    @ViewBuilder
    private var resolvedElementView: some View {
        if let rendered = engine.registry.renderView(for: node) {
            if !engine.registry.isContextSpecificModifierView(node.tagName),
               let style = node.style,
               !style.isEmpty
            {
                let parsed = modifierParser.parse(style)
                rendered
                    .environment(node)
                    .modifier(parsed.allAsViewModifiers)
            } else {
                rendered
                    .environment(node)
            }
        } else {
            unknownElementFallback
        }
    }

    @ViewBuilder
    private var unknownElementFallback: some View {
        let _ = Self.logger.debug("Unknown element tag '\(node.tagName, privacy: .public)'; rendering children fallback")
        SwiftUI.Group {
            node.childrenViews()
        }
        .environment(node)
    }

    @ViewBuilder
    private var textBody: some View {
        if !node.textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            SwiftUI.Text(node.textValue)
                .environment(node)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { newFrame in
                    let rect = FyreRect(
                        x: Double(newFrame.origin.x),
                        y: Double(newFrame.origin.y),
                        width: Double(newFrame.size.width),
                        height: Double(newFrame.size.height)
                    )
                    frameBox.lastFrame = rect
                    session.geometry.updateNode(
                        node.id,
                        frame: rect,
                        isRendered: true,
                        renderedText: node.textValue
                    )
                    session.notifyLayoutUpdated()
                }
                .onDisappear {
                    session.geometry.updateNode(
                        node.id,
                        frame: frameBox.lastFrame,
                        isRendered: false,
                        renderedText: nil
                    )
                }
        }
    }
}

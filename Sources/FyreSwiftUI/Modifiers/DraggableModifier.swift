import SwiftUI
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for making views draggable with string payloads.
/// The payload is a string that can be dropped onto drop destinations.
///
/// Usage:
/// ```html
/// <!-- Simple draggable with string payload -->
/// <text modifiers="draggable(\"item-1\")">Drag me</text>
///
/// <!-- Draggable with preview -->
/// <text modifiers="draggable(\"item-1\", preview: dragPreview)">
///   Drag me
///   <text template="dragPreview">Dragging...</text>
/// </text>
/// ```
///
/// JavaScript:
/// ```javascript
/// // Access the payload from the element's data attribute
/// element.dataset.dragPayload = "custom-payload";
/// ```
#if os(iOS) || os(macOS)
public enum DraggableModifier: @unchecked Sendable {
    case draggable(payload: String, preview: ViewReference?)
}

extension DraggableModifier: RuntimeViewModifier {
    public static var baseName: String { "draggable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["preview"], maxUnlabeled: 1, modifier: "DraggableModifier")
        guard let payload = syntax.unlabeledArgument(at: 0).flatMap({ String(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DraggableModifier", argument: "payload")
        }
        let preview: ViewReference? = try syntax.parseOptionalArgument(named: "preview", modifier: "DraggableModifier")
        self = .draggable(payload: payload, preview: preview)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        DraggableModifierBody(modifier: self, content: _content)
    }
}

private struct DraggableModifierBody<Content: View>: View {
    let modifier: DraggableModifier
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var activeNamespace: Namespace.ID? { fyreNamespace ?? fyreContext.namespace }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    @ViewBuilder
    private func propagated(_ viewRef: ViewReference) -> some View {
        if let activeNode, let activeSession {
            let resolvedContext = fyreContext.isAttached
                ? fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen)
                : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen)
            viewRef
                .environment(activeNode)
                .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                .environment(\.fyreContext, resolvedContext)
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else if let activeNode {
            viewRef
                .environment(activeNode)
                .environment(\.fyreContext, fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen))
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else if let activeSession {
            viewRef
                .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                .environment(\.fyreContext, FyreRenderContext(session: activeSession, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen))
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else {
            viewRef
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        }
    }

    var body: some View {
        if effectiveFrozen {
            content
        } else {
            switch modifier {
            case .draggable(let payload, let preview):
                if let preview {
                    content.draggable(payload) {
                        propagated(preview)
                    }
                } else {
                    content.draggable(payload)
                }
            }
        }
    }
}
#endif

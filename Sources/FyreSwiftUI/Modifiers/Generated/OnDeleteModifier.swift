import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling delete actions on list items.
/// Dispatches a custom event with the deleted indices via `FyreTabSession`.
public enum OnDeleteModifier: @unchecked Sendable {
    case onDelete(perform: String)
}

extension OnDeleteModifier: RuntimeViewModifier {
    public static var baseName: String { "onDelete" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
            ?? syntax.argument(named: "perform").flatMap({ String(syntax: $0.expression) })
            ?? "delete"
        self = .onDelete(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDelete(let perform):
            OnDeleteModifierBody(eventName: perform)
        }
    }
}

/// Helper view that creates a `ForEach` with `onDelete` support.
/// Since `onDelete` only applies to `DynamicViewContent`, we render a `ForEach` over the node's children.
private struct OnDeleteModifierBody: View {
    let eventName: String

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        ForEach(node.nonTemplateChildren()) { child in
            NodeView(node: child)
        }
        .onDelete { indexSet in
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["indices": Array(indexSet)]
            )
        }
    }
}

import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling move/reorder actions on list items.
/// Dispatches a custom event with `fromOffsets` and `toOffset` via `FyreTabSession`.
public enum OnMoveModifier: @unchecked Sendable {
    case onMove(perform: String)
}

extension OnMoveModifier: RuntimeViewModifier {
    public static var baseName: String { "onMove" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text })
            ?? syntax.argument(named: "perform").flatMap({ String(syntax: $0.expression) })
            ?? "move"
        self = .onMove(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onMove(let perform):
            OnMoveModifierBody(eventName: perform)
        }
    }
}

/// Helper view that creates a `ForEach` with `onMove` support.
/// Since `onMove` only applies to `DynamicViewContent`, we render a `ForEach` over the node's children.
private struct OnMoveModifierBody: View {
    let eventName: String

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        ForEach(node.nonTemplateChildren()) { child in
            NodeView(node: child)
        }
        .onMove { source, destination in
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "fromOffsets": Array(source),
                    "toOffset": destination
                ]
            )
        }
    }
}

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
            OnMoveModifierBody(eventName: perform, content: _content)
        }
    }
}

/// Helper view that creates a `ForEach` with `onMove` support.
/// Since `onMove` only applies to `DynamicViewContent`, we render a `ForEach` over the node's children.
private struct OnMoveModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let node {
            ForEach(node.nonTemplateChildren()) { child in
                NodeView(node: child)
            }
            .onMove { source, destination in
                guard let session else { return }
                session.dispatchCustomEvent(
                    node.id,
                    name: eventName,
                    detail: [
                        "fromOffsets": Array(source),
                        "toOffset": destination
                    ]
                )
            }
        } else {
            content
        }
    }
}

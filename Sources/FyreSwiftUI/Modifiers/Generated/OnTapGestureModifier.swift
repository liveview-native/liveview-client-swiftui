import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling tap gestures on views.
public enum OnTapGestureModifier: @unchecked Sendable {
    case onTapGesture(count: Int, perform: String)
}

extension OnTapGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "onTapGesture" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let count = syntax.argument(named: "count").flatMap({ Int(syntax: $0.expression) }) ?? 1
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "tap"
        self = .onTapGesture(count: count, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onTapGesture(let count, let perform):
            OnTapGestureModifierBody(count: count, eventName: perform, content: _content)
        }
    }
}

private struct OnTapGestureModifierBody<Content: View>: View {
    let count: Int
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node
    @Environment(FyreTabSession.self) private var session

    var body: some View {
        content.onTapGesture(count: count) {
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["count": count]
            )
        }
    }
}

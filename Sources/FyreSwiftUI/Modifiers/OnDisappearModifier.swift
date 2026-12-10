import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling view disappearance.
public enum OnDisappearModifier: @unchecked Sendable {
    case onDisappear(perform: String)
}

extension OnDisappearModifier: RuntimeViewModifier {
    public static var baseName: String { "onDisappear" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "disappear"
        self = .onDisappear(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDisappear(let perform):
            OnDisappearModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnDisappearModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onDisappear {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling URL open events.
public enum OnOpenURLModifier: @unchecked Sendable {
    case onOpenURL(perform: String)
}

extension OnOpenURLModifier: RuntimeViewModifier {
    public static var baseName: String { "onOpenURL" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "openURL"
        self = .onOpenURL(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onOpenURL(let perform):
            OnOpenURLModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnOpenURLModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onOpenURL { url in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["url": url.absoluteString]
            )
        }
    }
}

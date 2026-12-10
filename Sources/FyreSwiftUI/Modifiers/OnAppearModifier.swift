import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling view appearance.
public enum OnAppearModifier: @unchecked Sendable {
    case onAppear(perform: String)
}

extension OnAppearModifier: RuntimeViewModifier {
    public static var baseName: String { "onAppear" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "appear"
        self = .onAppear(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onAppear(let perform):
            OnAppearModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnAppearModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onAppear {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

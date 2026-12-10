import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling the exit command (Menu button on tvOS, Escape key on macOS).
#if os(macOS) || os(tvOS)
public enum OnExitCommandModifier: @unchecked Sendable {
    case onExitCommand(perform: String)
}

extension OnExitCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onExitCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "exitCommand"
        self = .onExitCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onExitCommand(let perform):
            OnExitCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnExitCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onExitCommand {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}
#endif

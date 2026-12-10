import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling delete command (macOS only).
#if os(macOS)
public enum OnDeleteCommandModifier: @unchecked Sendable {
    case onDeleteCommand(perform: String)
}

extension OnDeleteCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onDeleteCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "deleteCommand"
        self = .onDeleteCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDeleteCommand(let perform):
            OnDeleteCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnDeleteCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onDeleteCommand {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}
#endif

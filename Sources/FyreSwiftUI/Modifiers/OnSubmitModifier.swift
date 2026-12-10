import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling submit actions on text fields and other inputs.
public enum OnSubmitModifier: @unchecked Sendable {
    case onSubmit(of: SubmitTriggers, action: String)
}

extension OnSubmitModifier: RuntimeViewModifier {
    public static var baseName: String { "onSubmit" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let of = syntax.argument(named: "of").flatMap({ SubmitTriggers(syntax: $0.expression) }) ?? .text
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "submit"
        self = .onSubmit(of: of, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onSubmit(let of, let action):
            OnSubmitModifierBody(triggers: of, eventName: action, content: _content)
        }
    }
}

private struct OnSubmitModifierBody<Content: View>: View {
    let triggers: SubmitTriggers
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onSubmit(of: triggers) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

extension SubmitTriggers: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else { return nil }

        switch memberAccess.declName.baseName.text {
        case "text":
            self = .text
        case "search":
            self = .search
        default:
            return nil
        }
    }
}

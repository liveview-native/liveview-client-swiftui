import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling cut command (macOS only).
#if os(macOS)
public enum OnCutCommandModifier: @unchecked Sendable {
    case onCutCommand(perform: String)
}

extension OnCutCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onCutCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "cutCommand"
        self = .onCutCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onCutCommand(let perform):
            OnCutCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnCutCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onCutCommand {
            guard let node, let session else { return [] }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
            return []
        }
    }
}
#endif

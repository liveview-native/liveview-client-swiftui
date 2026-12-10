import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling copy command (macOS only).
#if os(macOS)
public enum OnCopyCommandModifier: @unchecked Sendable {
    case onCopyCommand(perform: String)
}

extension OnCopyCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onCopyCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "copyCommand"
        self = .onCopyCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onCopyCommand(let perform):
            OnCopyCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnCopyCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onCopyCommand {
            guard let node, let session else { return [] }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
            return []
        }
    }
}
#endif

import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for adding pull-to-refresh functionality to scrollable views.
public enum RefreshableModifier: @unchecked Sendable {
    case refreshable(action: String)
}

extension RefreshableModifier: RuntimeViewModifier {
    public static var baseName: String { "refreshable" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "refresh"
        self = .refreshable(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .refreshable(let action):
            RefreshableModifierBody(eventName: action, content: _content)
        }
    }
}

private struct RefreshableModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.refreshable {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

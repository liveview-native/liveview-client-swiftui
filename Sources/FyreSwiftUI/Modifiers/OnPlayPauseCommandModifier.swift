import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling play/pause commands on tvOS.
#if os(tvOS)
public enum OnPlayPauseCommandModifier: @unchecked Sendable {
    case onPlayPauseCommand(perform: String)
}

extension OnPlayPauseCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onPlayPauseCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "playPause"
        self = .onPlayPauseCommand(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onPlayPauseCommand(let perform):
            OnPlayPauseCommandModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnPlayPauseCommandModifierBody<Content: View>: View {
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onPlayPauseCommand {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}
#endif

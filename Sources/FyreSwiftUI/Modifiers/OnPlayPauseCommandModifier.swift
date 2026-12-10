import SwiftUI
import FyreBridge

/// Modifier for handling play/pause commands on tvOS.
#if os(tvOS)
public enum OnPlayPauseCommandModifier: @unchecked Sendable {
    case onPlayPauseCommand(perform: String)
}

extension OnPlayPauseCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onPlayPauseCommand" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 0,
            modifier: "OnPlayPauseCommandModifier"
        )
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnPlayPauseCommandModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "playPause"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onPlayPauseCommand {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
        }
    }
}
#endif

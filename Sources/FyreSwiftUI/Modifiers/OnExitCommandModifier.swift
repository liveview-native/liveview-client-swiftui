import SwiftUI
import FyreBridge

/// Modifier for handling the exit command (Menu button on tvOS, Escape key on macOS).
#if os(macOS) || os(tvOS)
public enum OnExitCommandModifier: @unchecked Sendable {
    case onExitCommand(perform: String)
}

extension OnExitCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onExitCommand" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 0,
            modifier: "OnExitCommandModifier"
        )
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnExitCommandModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "exitCommand"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onExitCommand {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
        }
    }
}
#endif

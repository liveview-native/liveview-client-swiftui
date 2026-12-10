#if os(macOS)
import SwiftUI
import FyreBridge

/// Modifier for handling Objective-C selector commands (macOS only).
public enum OnCommandModifier: @unchecked Sendable {
    case onCommand(selector: ObjectiveC.Selector, perform: String)
}

extension OnCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onCommand" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 1,
            modifier: "OnCommandModifier"
        )
        guard let selectorArg = syntax.unlabeledArgument(at: 0),
              let selectorName = String(syntax: selectorArg.expression),
              !selectorName.isEmpty else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnCommandModifier", argument: "selector")
        }
        let selector = ObjectiveC.Selector(selectorName)
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnCommandModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "command"
        }
        self = .onCommand(selector: selector, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onCommand(let selector, let perform):
            OnCommandModifierBody(selector: selector, eventName: perform, content: _content)
        }
    }
}

private struct OnCommandModifierBody<Content: View>: View {
    let selector: ObjectiveC.Selector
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

        content.onCommand(selector) {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["selector": String(describing: selector)]
            )
        }
    }
}
#endif

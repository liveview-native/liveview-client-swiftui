import SwiftUI
import FyreBridge

/// Modifier for handling tap gestures on views.
public enum OnTapGestureModifier: @unchecked Sendable {
    case onTapGesture(count: Int, perform: String)
}

extension OnTapGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "onTapGesture" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["count", "perform"],
            maxUnlabeled: 0,
            modifier: "OnTapGestureModifier"
        )
        let count: Int = try syntax.parseDefaultArgument(
            named: "count",
            default: 1,
            modifier: "OnTapGestureModifier"
        )
        guard count > 0 else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnTapGestureModifier",
                argument: "count",
                reason: "count must be > 0"
            )
        }

        let perform: String
        if let performArg = syntax.argument(named: "perform") {
            guard let name = performArg.expression.identifierName ?? String(syntax: performArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnTapGestureModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "tap"
        }

        self = .onTapGesture(count: count, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onTapGesture(let count, let perform):
            OnTapGestureModifierBody(count: max(1, count), eventName: perform, content: _content)
        }
    }
}

private struct OnTapGestureModifierBody<Content: View>: View {
    let count: Int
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

        content.onTapGesture(count: max(1, count)) {
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["count": count]
            )
        }
    }
}

import SwiftUI
import FyreBridge

/// Modifier for handling move/reorder actions on list items.
/// Propagates the move action through `EnvironmentValues.fyreDynamicListActions`
/// without replacing `content`.
public enum OnMoveModifier: Sendable {
    case onMove(perform: String?)
}

extension OnMoveModifier: RuntimeViewModifier {
    public static var baseName: String { "onMove" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 0,
            modifier: "OnMoveModifier"
        )

        let perform: String?
        if let performArg = syntax.argument(named: "perform") {
            if performArg.expression.isNil {
                perform = nil
            } else if let name = performArg.expression.identifierName ?? String(syntax: performArg.expression),
                      !name.isEmpty {
                perform = name
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnMoveModifier",
                    argument: "perform",
                    reason: "expected an event name identifier, string literal, or nil"
                )
            }
        } else {
            perform = "move"
        }

        self = .onMove(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onMove(let perform):
            OnMoveModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnMoveModifierBody<Content: View>: View {
    let eventName: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.transformEnvironment(\.fyreDynamicListActions) { actions in
            guard !frozen else { return }
            if let eventName, let activeNode {
                actions.onMove = FyreDynamicListActions.MoveAction(
                    ownerNodeID: activeNode.id,
                    eventName: eventName
                )
            } else if eventName == nil {
                actions.onMove = nil
            }
        }
    }
}

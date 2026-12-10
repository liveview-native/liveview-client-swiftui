import SwiftUI
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling dropped string content.
#if os(iOS) || os(macOS)
public enum DropDestinationModifier: @unchecked Sendable {
    case dropDestination(action: String, isTargeted: String?)
}

extension DropDestinationModifier: RuntimeViewModifier {
    public static var baseName: String { "dropDestination" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["action", "isTargeted"], maxUnlabeled: 0, modifier: "DropDestinationModifier")
        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "DropDestinationModifier",
                    argument: "action",
                    reason: "expected event handler identifier"
                )
            }
            action = name
        } else {
            action = "drop"
        }

        let isTargeted: String?
        if let targetedArg = syntax.argument(named: "isTargeted") {
            if targetedArg.expression.isNil {
                isTargeted = nil
            } else if let name = targetedArg.expression.identifierName {
                isTargeted = name
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "DropDestinationModifier",
                    argument: "isTargeted",
                    reason: "expected event handler identifier or nil"
                )
            }
        } else {
            isTargeted = nil
        }

        self = .dropDestination(action: action, isTargeted: isTargeted)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .dropDestination(let action, let isTargeted):
            DropDestinationModifierBody(
                actionEvent: action,
                isTargetedEvent: isTargeted,
                content: _content
            )
        }
    }
}

private struct DropDestinationModifierBody<Content: View>: View {
    let actionEvent: String
    let isTargetedEvent: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        content.dropDestination(for: String.self) { items, location in
            guard !effectiveFrozen, let activeNode, let activeSession else { return false }
            let x = location.x.isFinite ? Double(location.x) : 0
            let y = location.y.isFinite ? Double(location.y) : 0
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: actionEvent,
                detail: [
                    "items": items,
                    "location": ["x": x, "y": y]
                ]
            )
            return true
        } isTargeted: { targeted in
            guard !effectiveFrozen, let isTargetedEvent, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: isTargetedEvent,
                detail: ["isTargeted": targeted]
            )
        }
    }
}
#endif

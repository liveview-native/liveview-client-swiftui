import SwiftUI
import FyreBridge
import UniformTypeIdentifiers

/// Shared environment contract carrying dynamic list actions (`onDelete`, `onMove`, `onInsert`)
/// from view modifiers to enclosing `List`, `Section`, and `Group` `ForEach` builders.
public struct FyreDynamicListActions: Sendable, Equatable {
    public struct DeleteAction: Sendable, Equatable {
        public let ownerNodeID: FyreNodeID
        public let eventName: String
        public init(ownerNodeID: FyreNodeID, eventName: String) {
            self.ownerNodeID = ownerNodeID
            self.eventName = eventName
        }
    }

    public struct MoveAction: Sendable, Equatable {
        public let ownerNodeID: FyreNodeID
        public let eventName: String
        public init(ownerNodeID: FyreNodeID, eventName: String) {
            self.ownerNodeID = ownerNodeID
            self.eventName = eventName
        }
    }

    public struct InsertAction: Sendable, Equatable {
        public let ownerNodeID: FyreNodeID
        public let contentTypes: [UTType]
        public let eventName: String
        public init(ownerNodeID: FyreNodeID, contentTypes: [UTType], eventName: String) {
            self.ownerNodeID = ownerNodeID
            self.contentTypes = contentTypes
            self.eventName = eventName
        }
    }

    public var onDelete: DeleteAction?
    public var onMove: MoveAction?
    public var onInsert: InsertAction?

    public init(
        onDelete: DeleteAction? = nil,
        onMove: MoveAction? = nil,
        onInsert: InsertAction? = nil
    ) {
        self.onDelete = onDelete
        self.onMove = onMove
        self.onInsert = onInsert
    }
}

extension EnvironmentValues {
    @Entry public var fyreDynamicListActions: FyreDynamicListActions = FyreDynamicListActions()
}

/// Modifier for handling delete actions on list items.
/// Propagates the delete action through `EnvironmentValues.fyreDynamicListActions`
/// without replacing `content`.
public enum OnDeleteModifier: Sendable {
    case onDelete(perform: String?)
}

extension OnDeleteModifier: RuntimeViewModifier {
    public static var baseName: String { "onDelete" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 0,
            modifier: "OnDeleteModifier"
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
                    modifier: "OnDeleteModifier",
                    argument: "perform",
                    reason: "expected an event name identifier, string literal, or nil"
                )
            }
        } else {
            perform = "delete"
        }

        self = .onDelete(perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDelete(let perform):
            OnDeleteModifierBody(eventName: perform, content: _content)
        }
    }
}

private struct OnDeleteModifierBody<Content: View>: View {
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
                actions.onDelete = FyreDynamicListActions.DeleteAction(
                    ownerNodeID: activeNode.id,
                    eventName: eventName
                )
            } else if eventName == nil {
                actions.onDelete = nil
            }
        }
    }
}

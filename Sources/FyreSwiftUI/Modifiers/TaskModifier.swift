import SwiftUI
import FyreBridge

/// Source of the identity value observed by `.task(id:)`.
public enum TaskIDSource: Sendable, Equatable {
    case attribute(String)
    case literal(String)
}

/// Modifier for handling asynchronous tasks when a view appears or an `id:` value changes.
public enum TaskModifier: @unchecked Sendable {
    case task(priority: TaskPriority, action: String)
    case taskWithID(id: TaskIDSource, priority: TaskPriority, action: String)
}

extension TaskModifier: RuntimeViewModifier {
    public static var baseName: String { "task" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["id", "priority", "action"],
            maxUnlabeled: 0,
            modifier: "TaskModifier"
        )

        let priority: TaskPriority = try syntax.parseDefaultArgument(
            named: "priority",
            default: .userInitiated,
            modifier: "TaskModifier"
        )

        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName ?? String(syntax: actionArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "TaskModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "task"
        }

        if let idArg = syntax.argument(named: "id") {
            let source = try Self.parseIDSource(idArg.expression)
            self = .taskWithID(id: source, priority: priority, action: action)
        } else {
            self = .task(priority: priority, action: action)
        }
    }

    private static func parseIDSource(_ expr: ModifierExpr) throws -> TaskIDSource {
        if let ident = expr.identifierName {
            let attr = ident.hasPrefix("$") ? String(ident.dropFirst()) : ident
            guard !attr.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "TaskModifier",
                    argument: "id",
                    reason: "empty attribute identifier"
                )
            }
            return .attribute(attr)
        }
        if let stringValue = String(syntax: expr) {
            return .literal(stringValue)
        }
        if let intValue = Int(syntax: expr) {
            return .literal(String(intValue))
        }
        if let doubleValue = Double(finiteSyntax: expr) {
            return .literal(String(doubleValue))
        }
        if let boolValue = Bool(syntax: expr) {
            return .literal(boolValue ? "true" : "false")
        }
        if let memberName = expr.memberName {
            return .literal(memberName)
        }
        throw ModifierParseError.invalidArgumentValue(
            modifier: "TaskModifier",
            argument: "id",
            reason: "could not parse '\(expr.boundedDescription())' as a task id"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .task(let priority, let action):
            TaskModifierBody(idSource: nil, priority: priority, eventName: action, content: _content)
        case .taskWithID(let idSource, let priority, let action):
            TaskModifierBody(idSource: idSource, priority: priority, eventName: action, content: _content)
        }
    }
}

private struct TaskModifierBody<Content: View>: View {
    let idSource: TaskIDSource?
    let priority: TaskPriority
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

        if let idSource {
            let resolvedID: String? = switch idSource {
            case .attribute(let name):
                activeNode?.attributes[name]
            case .literal(let value):
                value
            }

            content.task(id: resolvedID, priority: priority) {
                guard !frozen, let activeNode, let activeSession else { return }
                if let resolvedID {
                    activeSession.dispatchCustomEvent(
                        activeNode.id,
                        name: eventName,
                        detail: ["id": resolvedID]
                    )
                } else {
                    activeSession.dispatchCustomEvent(
                        activeNode.id,
                        name: eventName,
                        detailJSON: "{}"
                    )
                }
            }
        } else {
            content.task(priority: priority) {
                guard !frozen, let activeNode, let activeSession else { return }
                activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
            }
        }
    }
}

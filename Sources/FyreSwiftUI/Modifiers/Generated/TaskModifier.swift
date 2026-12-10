import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling asynchronous tasks when a view appears.
public enum TaskModifier: @unchecked Sendable {
    case task(priority: TaskPriority, action: String)
}

extension TaskModifier: RuntimeViewModifier {
    public static var baseName: String { "task" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let priority = syntax.argument(named: "priority").flatMap({ TaskPriority(syntax: $0.expression) }) ?? .userInitiated
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "task"
        self = .task(priority: priority, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .task(let priority, let action):
            TaskModifierBody(priority: priority, eventName: action, content: _content)
        }
    }
}

private struct TaskModifierBody<Content: View>: View {
    let priority: TaskPriority
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.task(priority: priority) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(node.id, name: eventName, detailJSON: "{}")
        }
    }
}

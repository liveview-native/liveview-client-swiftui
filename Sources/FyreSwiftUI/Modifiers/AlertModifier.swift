import SwiftUI
import SwiftSyntax
import FyreBridge

/// Simplified AlertModifier that supports the most common alert patterns.
///
/// Supported variants:
/// - `alert("Title", isPresented: $showAlert, actions: actions)`
/// - `alert("Title", isPresented: $showAlert, actions: actions, message: message)`
@MainActor
public enum AlertModifier: @unchecked Sendable {
    /// alert(title, isPresented: $binding, actions: { ... })
    case titleIsPresentedActions(title: String, isPresented: NodeBinding<Bool>, actions: ViewReference)

    /// alert(title, isPresented: $binding, actions: { ... }, message: { ... })
    case titleIsPresentedActionsMessage(title: String, isPresented: NodeBinding<Bool>, actions: ViewReference, message: ViewReference)
}

extension AlertModifier: RuntimeViewModifier {
    public static var baseName: String { "alert" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        // Try to parse: alert("Title", isPresented: $binding, actions: ..., message: ...)
        do {
            try syntax.validateArguments(allowedLabels: ["isPresented", "actions", "message"], maxUnlabeled: 1, modifier: "AlertModifier")
            guard let title = syntax.unlabeledArgument(at: 0).flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AlertModifier", argument: "title")
            }
            guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AlertModifier", argument: "isPresented")
            }
            guard let actions = syntax.argument(named: "actions").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AlertModifier", argument: "actions")
            }
            if let messageArg = syntax.argument(named: "message") {
                guard let message = ViewReference(syntax: messageArg.expression) else {
                    throw ModifierParseError.invalidArgumentValue(modifier: "AlertModifier", argument: "message", reason: "expected template reference identifier")
                }
                self = .titleIsPresentedActionsMessage(title: title, isPresented: isPresented, actions: actions, message: message)
                return
            }
            self = .titleIsPresentedActions(title: title, isPresented: isPresented, actions: actions)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "AlertModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        AlertModifierBody(modifier: self, content: _content)
    }
}

/// Internal view that resolves NodeBinding to Binding at runtime using environment
/// and forwards full Fyre session/node environment onto alert actions and messages.
private struct AlertModifierBody: View {
    let modifier: AlertModifier
    let content: AlertModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let node, let session {
            switch modifier {
            case .titleIsPresentedActions(let title, let isPresented, let actions):
                content.alert(title, isPresented: isPresented.binding(node: node, session: session)) {
                    actions
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
            case .titleIsPresentedActionsMessage(let title, let isPresented, let actions, let message):
                content.alert(title, isPresented: isPresented.binding(node: node, session: session)) {
                    actions
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                } message: {
                    message
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
            }
        } else {
            content
        }
    }
}

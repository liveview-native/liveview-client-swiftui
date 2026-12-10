import SwiftUI
import SwiftSyntax
import FyreBridge

/// Confirmation dialog presentation modifier using NodeBinding for `$identifier` syntax.
///
/// ## Usage
/// ```html
/// <vstack modifiers='confirmationDialog("Choose Option", isPresented: $showDialog, titleVisibility: .visible, actions: dialogActions)'>
///     <button template="dialogActions">
///         <text template="label">Option 1</text>
///     </button>
///     <button>
///         <text template="label">Show Dialog</text>
///     </button>
/// </vstack>
/// ```
@MainActor
public enum ConfirmationDialogModifier: @unchecked Sendable {
    case titleIsPresentedActions(title: String, isPresented: NodeBinding<Bool>, titleVisibility: Visibility, actions: ViewReference)
    case titleIsPresentedActionsMessage(title: String, isPresented: NodeBinding<Bool>, titleVisibility: Visibility, actions: ViewReference, message: ViewReference)
}

extension ConfirmationDialogModifier: RuntimeViewModifier {
    public static var baseName: String { "confirmationDialog" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        do {
            try syntax.validateArguments(
                allowedLabels: ["isPresented", "titleVisibility", "actions", "message"],
                maxUnlabeled: 1,
                modifier: "ConfirmationDialogModifier"
            )
            guard let title = syntax.unlabeledArgument(at: 0).flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ConfirmationDialogModifier", argument: "title")
            }
            guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ConfirmationDialogModifier", argument: "isPresented")
            }
            let titleVisibility: Visibility = try syntax.parseDefaultArgument(
                named: "titleVisibility",
                default: .automatic,
                modifier: "ConfirmationDialogModifier"
            )
            guard let actions = syntax.argument(named: "actions").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ConfirmationDialogModifier", argument: "actions")
            }
            if let messageArg = syntax.argument(named: "message") {
                guard let message = ViewReference(syntax: messageArg.expression) else {
                    throw ModifierParseError.invalidArgumentValue(modifier: "ConfirmationDialogModifier", argument: "message", reason: "expected template reference identifier")
                }
                self = .titleIsPresentedActionsMessage(
                    title: title,
                    isPresented: isPresented,
                    titleVisibility: titleVisibility,
                    actions: actions,
                    message: message
                )
                return
            }
            self = .titleIsPresentedActions(
                title: title,
                isPresented: isPresented,
                titleVisibility: titleVisibility,
                actions: actions
            )
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "ConfirmationDialogModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        ConfirmationDialogModifierBody(modifier: self, content: _content)
    }
}

private struct ConfirmationDialogModifierBody: View {
    let modifier: ConfirmationDialogModifier
    let content: ConfirmationDialogModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let node, let session {
            switch modifier {
            case .titleIsPresentedActions(let title, let isPresented, let titleVisibility, let actions):
                content.confirmationDialog(
                    title,
                    isPresented: isPresented.binding(node: node, session: session),
                    titleVisibility: titleVisibility
                ) {
                    actions
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
            case .titleIsPresentedActionsMessage(let title, let isPresented, let titleVisibility, let actions, let message):
                content.confirmationDialog(
                    title,
                    isPresented: isPresented.binding(node: node, session: session),
                    titleVisibility: titleVisibility
                ) {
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

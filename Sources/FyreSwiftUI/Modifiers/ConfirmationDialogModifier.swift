import SwiftUI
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

    public init(syntax: ModifierCall) throws {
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var activeNamespace: Namespace.ID? { fyreNamespace ?? fyreContext.namespace }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        if !effectiveFrozen, let activeNode, let activeSession {
            let resolvedContext = fyreContext.isAttached
                ? fyreContext.withNode(activeNode).withFrozenSnapshot(false)
                : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: false)
            switch modifier {
            case .titleIsPresentedActions(let title, let isPresented, let titleVisibility, let actions):
                content.confirmationDialog(
                    title,
                    isPresented: isPresented.binding(node: activeNode, session: activeSession),
                    titleVisibility: titleVisibility
                ) {
                    actions
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
            case .titleIsPresentedActionsMessage(let title, let isPresented, let titleVisibility, let actions, let message):
                content.confirmationDialog(
                    title,
                    isPresented: isPresented.binding(node: activeNode, session: activeSession),
                    titleVisibility: titleVisibility
                ) {
                    actions
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                } message: {
                    message
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
            }
        } else {
            content
        }
    }
}

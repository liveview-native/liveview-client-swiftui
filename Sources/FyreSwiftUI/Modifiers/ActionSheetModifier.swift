#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import SwiftUI
import FyreBridge

/// ActionSheet presentation modifier using NodeBinding for `$identifier` syntax.
///
/// NOTE: ActionSheet is deprecated as of iOS 15. Consider using `confirmationDialog` instead.
///
/// ## Usage
/// ```html
/// <vstack modifiers='actionSheet("Choose Option", isPresented: $showSheet, buttons: sheetButtons)'>
///     <button template="sheetButtons">
///         <text template="label">Option 1</text>
///     </button>
///     <button>
///         <text template="label">Show Action Sheet</text>
///     </button>
/// </vstack>
/// ```
///
/// ## With Message
/// ```html
/// <vstack modifiers='actionSheet("Title", isPresented: $showSheet, message: "Pick an option", buttons: sheetButtons)'>
///     ...
/// </vstack>
/// ```
@available(iOS, deprecated: 15.0, message: "Use confirmationDialog instead")
@available(tvOS, deprecated: 15.0, message: "Use confirmationDialog instead")
@available(watchOS, deprecated: 8.0, message: "Use confirmationDialog instead")
@available(visionOS, deprecated: 1.0, message: "Use confirmationDialog instead")
@MainActor
public enum ActionSheetModifier: @unchecked Sendable {
    /// actionSheet(title, isPresented: $binding, buttons: { ... })
    case titleIsPresentedButtons(title: String, isPresented: NodeBinding<Bool>, buttons: ViewReference)

    /// actionSheet(title, isPresented: $binding, message: "...", buttons: { ... })
    case titleIsPresentedMessageButtons(title: String, isPresented: NodeBinding<Bool>, message: String, buttons: ViewReference)
}

@available(iOS, deprecated: 15.0)
@available(tvOS, deprecated: 15.0)
@available(watchOS, deprecated: 8.0)
@available(visionOS, deprecated: 1.0)
extension ActionSheetModifier: RuntimeViewModifier {
    public static var baseName: String { "actionSheet" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["isPresented", "message", "buttons"], maxUnlabeled: 1, modifier: "ActionSheetModifier")

        guard let title = syntax.unlabeledArgument(at: 0).flatMap({ String(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ActionSheetModifier", argument: "title")
        }
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ActionSheetModifier", argument: "isPresented")
        }
        guard let buttons = syntax.argument(named: "buttons").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ActionSheetModifier", argument: "buttons")
        }

        if let messageArg = syntax.argument(named: "message") {
            guard let message = String(syntax: messageArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ActionSheetModifier",
                    argument: "message",
                    reason: "expected a String literal"
                )
            }
            self = .titleIsPresentedMessageButtons(title: title, isPresented: isPresented, message: message, buttons: buttons)
            return
        }

        self = .titleIsPresentedButtons(title: title, isPresented: isPresented, buttons: buttons)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        ActionSheetModifierBody(modifier: self, content: _content)
    }
}

@available(iOS, deprecated: 15.0)
@available(tvOS, deprecated: 15.0)
@available(watchOS, deprecated: 8.0)
@available(visionOS, deprecated: 1.0)
private struct ActionSheetModifierBody: View {
    let modifier: ActionSheetModifier
    let content: ActionSheetModifier.Content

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
            case .titleIsPresentedButtons(let title, let isPresented, let buttons):
                content.confirmationDialog(title, isPresented: isPresented.binding(node: activeNode, session: activeSession), titleVisibility: .visible) {
                    buttons
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
            case .titleIsPresentedMessageButtons(let title, let isPresented, let message, let buttons):
                content.confirmationDialog(title, isPresented: isPresented.binding(node: activeNode, session: activeSession), titleVisibility: .visible) {
                    buttons
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                } message: {
                    SwiftUI.Text(message)
                }
            }
        } else {
            content
        }
    }
}
#endif

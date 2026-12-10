import SwiftUI
import FyreBridge

/// Modifier for dialog suppression toggle (macOS 14+).
///
/// Enables user suppression of dialogs and alerts presented within, with a custom
/// suppression message on macOS. This modifier is unused on other platforms.
///
/// ## Usage
/// ```html
/// <vstack modifiers='confirmationDialog("Delete?", isPresented: $showDelete, actions: deleteActions).dialogSuppressionToggle("Don't ask again", isSuppressed: $suppressDialog)'>
///     ...
/// </vstack>
/// ```
///
/// ## Event Handling
/// The `$suppressDialog` binding will dispatch a `suppressdialogchanged` event when toggled:
/// ```javascript
/// element.addEventListener("suppressdialogchanged", (event) => {
///     console.log("Suppression state:", event.detail.value);
/// });
/// ```
@MainActor
public enum DialogSuppressionToggleModifier: @unchecked Sendable {
    /// dialogSuppressionToggle("Title", isSuppressed: $binding)
    case titleIsSuppressed(title: String, isSuppressed: NodeBinding<Bool>)

    /// dialogSuppressionToggle(isSuppressed: $binding)
    case isSuppressed(isSuppressed: NodeBinding<Bool>)
}

extension DialogSuppressionToggleModifier: RuntimeViewModifier {
    public static var baseName: String { "dialogSuppressionToggle" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["isSuppressed"], maxUnlabeled: 1, modifier: "DialogSuppressionToggleModifier")
        guard let isSuppressed = syntax.argument(named: "isSuppressed").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DialogSuppressionToggleModifier", argument: "isSuppressed")
        }

        if let titleArg = syntax.unlabeledArgument(at: 0) {
            guard let title = String(syntax: titleArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "DialogSuppressionToggleModifier",
                    argument: "title",
                    reason: "expected String literal"
                )
            }
            self = .titleIsSuppressed(title: title, isSuppressed: isSuppressed)
            return
        }

        self = .isSuppressed(isSuppressed: isSuppressed)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        DialogSuppressionToggleModifierBody(modifier: self, content: _content)
    }
}

/// Internal view that resolves NodeBinding to Binding at runtime using environment.
private struct DialogSuppressionToggleModifierBody: View {
    let modifier: DialogSuppressionToggleModifier
    let content: DialogSuppressionToggleModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        if !effectiveFrozen, let activeNode, let activeSession {
            switch modifier {
            case .titleIsSuppressed(let title, let isSuppressed):
                content.dialogSuppressionToggle(title, isSuppressed: isSuppressed.binding(node: activeNode, session: activeSession))
            case .isSuppressed(let isSuppressed):
                content.dialogSuppressionToggle(isSuppressed: isSuppressed.binding(node: activeNode, session: activeSession))
            }
        } else {
            content
        }
    }
}
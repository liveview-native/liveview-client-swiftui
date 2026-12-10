#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
import SwiftUI
import SwiftSyntax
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

    public init(syntax: FunctionCallExprSyntax) throws {
        // Try to parse: actionSheet("Title", isPresented: $binding, message: "...", buttons: { ... })
        if let title = (syntax.arguments.first).flatMap({ String(syntax: $0.expression) }),
           let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let message = syntax.argument(named: "message").flatMap({ String(syntax: $0.expression) }),
           let buttons = syntax.argument(named: "buttons").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .titleIsPresentedMessageButtons(title: title, isPresented: isPresented, message: message, buttons: buttons)
            return
        }

        // Try to parse: actionSheet("Title", isPresented: $binding, buttons: { ... })
        if let title = (syntax.arguments.first).flatMap({ String(syntax: $0.expression) }),
           let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let buttons = syntax.argument(named: "buttons").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .titleIsPresentedButtons(title: title, isPresented: isPresented, buttons: buttons)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "ActionSheetModifier", errors: [])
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

    var body: some View {
        if let node, let session {
            switch modifier {
            case .titleIsPresentedButtons(let title, let isPresented, let buttons):
                content.confirmationDialog(title, isPresented: isPresented.binding(node: node, session: session), titleVisibility: .visible) {
                    buttons
                }
            case .titleIsPresentedMessageButtons(let title, let isPresented, let message, let buttons):
                content.confirmationDialog(title, isPresented: isPresented.binding(node: node, session: session), titleVisibility: .visible) {
                    buttons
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

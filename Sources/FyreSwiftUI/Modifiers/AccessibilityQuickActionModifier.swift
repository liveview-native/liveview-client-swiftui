import SwiftUI
import SwiftSyntax
import FyreBridge

/// Simplified AccessibilityQuickActionModifier for watchOS accessibility quick actions.
///
/// Supported variants:
/// - `accessibilityQuickAction(style: .outline, content: contentView)`
/// - `accessibilityQuickAction(style: .outline, isActive: $isActive, content: contentView)`
///
/// ## Usage
/// ```html
/// <vstack modifiers='accessibilityQuickAction(style: .outline, content: quickActionContent)'>
///     <text template="quickActionContent">Quick Action</text>
/// </vstack>
/// ```
///
/// Note: This modifier is only available on watchOS 9.0+
@MainActor
public enum AccessibilityQuickActionModifier: @unchecked Sendable {
    public enum Style: Sendable {
        case outline
        case prompt

        init?(syntax: some SyntaxProtocol) {
            guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
                return nil
            }
            switch memberAccess.declName.baseName.text {
            case "outline":
                self = .outline
            case "prompt":
                self = .prompt
            default:
                return nil
            }
        }
    }

    /// accessibilityQuickAction(style:, content:)
    case styleContent(style: Style, content: ViewReference)

    /// accessibilityQuickAction(style:, isActive:, content:)
    case styleIsActiveContent(style: Style, isActive: NodeBinding<Bool>, content: ViewReference)
}

extension AccessibilityQuickActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityQuickAction" }

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(watchOS)
        var errors: [Error] = []

        // Try to parse: accessibilityQuickAction(style:, isActive:, content:)
        do {
            guard let style = syntax.argument(named: "style").flatMap({ Style(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "style")
            }
            guard let isActive = syntax.argument(named: "isActive").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "isActive")
            }
            guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "content")
            }
            self = .styleIsActiveContent(style: style, isActive: isActive, content: content)
            return
        } catch {
            errors.append(error)
        }

        // Try to parse: accessibilityQuickAction(style:, content:)
        do {
            guard let style = syntax.argument(named: "style").flatMap({ Style(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "style")
            }
            guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "content")
            }
            self = .styleContent(style: style, content: content)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityQuickActionModifier", errors: errors)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityQuickActionModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(watchOS)
        AccessibilityQuickActionModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(watchOS)
/// Internal view that resolves NodeBinding to Binding at runtime using environment.
private struct AccessibilityQuickActionModifierBody: View {
    let modifier: AccessibilityQuickActionModifier
    let content: AccessibilityQuickActionModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        switch modifier {
        case .styleContent(let style, let contentView):
            switch style {
            case .outline:
                content.accessibilityQuickAction(style: .outline) {
                    contentView
                }
            case .prompt:
                content.accessibilityQuickAction(style: .prompt) {
                    contentView
                }
            }
        case .styleIsActiveContent(let style, let isActive, let contentView):
            if let node, let session {
                switch style {
                case .outline:
                    content.accessibilityQuickAction(style: .outline, isActive: isActive.binding(node: node, session: session)) {
                        contentView
                    }
                case .prompt:
                    content.accessibilityQuickAction(style: .prompt, isActive: isActive.binding(node: node, session: session)) {
                        contentView
                    }
                }
            } else {
                content
            }
        }
    }
}
#endif

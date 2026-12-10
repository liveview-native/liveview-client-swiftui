import SwiftUI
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

        init?(syntax: ModifierExpr) {
            guard let name = syntax.memberName(allowingBase: "AccessibilityQuickActionStyle") else {
                return nil
            }
            switch name {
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

    public init(syntax: ModifierCall) throws {
        #if os(watchOS)
        try syntax.validateArguments(allowedLabels: ["style", "isActive", "content"], maxUnlabeled: 0, modifier: "AccessibilityQuickActionModifier")

        guard let style = syntax.argument(named: "style").flatMap({ Style(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "style")
        }
        guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityQuickActionModifier", argument: "content")
        }

        if let isActiveArg = syntax.argument(named: "isActive") {
            guard let isActive = NodeBinding<Bool>(syntax: isActiveArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "AccessibilityQuickActionModifier",
                    argument: "isActive",
                    reason: "expected $binding"
                )
            }
            self = .styleIsActiveContent(style: style, isActive: isActive, content: content)
            return
        }

        self = .styleContent(style: style, content: content)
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
    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var activeNamespace: Namespace.ID? { fyreNamespace ?? fyreContext.namespace }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    @ViewBuilder
    private func propagated(_ viewRef: ViewReference) -> some View {
        if let activeNode, let activeSession {
            let resolvedContext = fyreContext.isAttached
                ? fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen)
                : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen)
            viewRef
                .environment(activeNode)
                .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                .environment(\.fyreContext, resolvedContext)
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else if let activeNode {
            viewRef
                .environment(activeNode)
                .environment(\.fyreContext, fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen))
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else if let activeSession {
            viewRef
                .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                .environment(\.fyreContext, FyreRenderContext(session: activeSession, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen))
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        } else {
            viewRef
                .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                .environment(\.fyreStackAxis, nil)
        }
    }

    var body: some View {
        if effectiveFrozen {
            content
        } else {
            switch modifier {
            case .styleContent(let style, let contentView):
                switch style {
                case .outline:
                    content.accessibilityQuickAction(style: .outline) {
                        propagated(contentView)
                    }
                case .prompt:
                    content.accessibilityQuickAction(style: .prompt) {
                        propagated(contentView)
                    }
                }
            case .styleIsActiveContent(let style, let isActive, let contentView):
                if let activeNode, let activeSession {
                    switch style {
                    case .outline:
                        content.accessibilityQuickAction(style: .outline, isActive: isActive.binding(node: activeNode, session: activeSession)) {
                            propagated(contentView)
                        }
                    case .prompt:
                        content.accessibilityQuickAction(style: .prompt, isActive: isActive.binding(node: activeNode, session: activeSession)) {
                            propagated(contentView)
                        }
                    }
                } else {
                    content
                }
            }
        }
    }
}
#endif

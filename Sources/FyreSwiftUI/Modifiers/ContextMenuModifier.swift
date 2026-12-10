import SwiftUI

/// Modifier for adding context menus to views.
/// Supports:
/// - `.contextMenu(menuItems: myMenu)` - basic context menu
/// - `.contextMenu(menuItems: myMenu, preview: myPreview)` - with custom preview
public enum ContextMenuModifier: @unchecked Sendable {
    case menuItems(ViewReference)
    case menuItemsWithPreview(menuItems: ViewReference, preview: ViewReference)
}

extension ContextMenuModifier: RuntimeViewModifier {
    public static var baseName: String { "contextMenu" }

    public init(syntax: ModifierCall) throws {
        // Try .contextMenu(menuItems: myMenu, preview: myPreview)
        if syntax.argument(named: "preview") != nil {
            try syntax.validateArguments(allowedLabels: ["menuItems", "preview"], maxUnlabeled: 0, modifier: "ContextMenuModifier")
            guard let menuItems = syntax.argument(named: "menuItems").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ContextMenuModifier", argument: "menuItems")
            }
            guard let preview = syntax.argument(named: "preview").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ContextMenuModifier", argument: "preview")
            }
            self = .menuItemsWithPreview(menuItems: menuItems, preview: preview)
            return
        }

        // Try .contextMenu(menuItems: myMenu)
        if syntax.argument(named: "menuItems") != nil {
            try syntax.validateArguments(allowedLabels: ["menuItems"], maxUnlabeled: 0, modifier: "ContextMenuModifier")
            guard let menuItems = syntax.argument(named: "menuItems").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ContextMenuModifier", argument: "menuItems")
            }
            self = .menuItems(menuItems)
            return
        }

        // Try .contextMenu(myMenu) - positional argument
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "ContextMenuModifier")
        if let firstArg = syntax.unlabeledArgument(at: 0),
           let menuItems = ViewReference(syntax: firstArg.expression) {
            self = .menuItems(menuItems)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "ContextMenuModifier", errors: [])
    }
    
    @ViewBuilder
    public func body(content _content: Content) -> some View {
        ContextMenuModifierBody(modifier: self, content: _content)
    }
}

private struct ContextMenuModifierBody<Content: View>: View {
    let modifier: ContextMenuModifier
    let content: Content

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
            case .menuItems(let menuItems):
                content.contextMenu {
                    propagated(menuItems)
                }
            case .menuItemsWithPreview(let menuItems, let preview):
                #if !os(watchOS)
                content.contextMenu(
                    menuItems: { propagated(menuItems) },
                    preview: { propagated(preview) }
                )
                #else
                let _ = preview
                content.contextMenu {
                    propagated(menuItems)
                }
                #endif
            }
        }
    }
}
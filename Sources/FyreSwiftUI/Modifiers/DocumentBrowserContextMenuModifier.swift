import SwiftUI

/// Modifier for adding document browser context menus to views.
/// Supports:
/// - `.documentBrowserContextMenu(menu: myMenu)` - adds a context menu to document browser items
///
/// Available on iOS 18.1+
public enum DocumentBrowserContextMenuModifier: @unchecked Sendable {
    #if os(iOS)
    case documentBrowserContextMenu(menu: ViewReference)
    #else
    case _unavailable
    #endif
}

extension DocumentBrowserContextMenuModifier: RuntimeViewModifier {
    public static var baseName: String { "documentBrowserContextMenu" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS)
        // Try .documentBrowserContextMenu(menu: myMenu)
        if syntax.argument(named: "menu") != nil {
            try syntax.validateArguments(allowedLabels: ["menu"], maxUnlabeled: 0, modifier: "DocumentBrowserContextMenuModifier")
            guard let menu = syntax.argument(named: "menu").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "DocumentBrowserContextMenuModifier",
                    argument: "menu",
                    reason: "expected template reference identifier"
                )
            }
            self = .documentBrowserContextMenu(menu: menu)
            return
        }

        // Try .documentBrowserContextMenu(myMenu) - positional argument
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "DocumentBrowserContextMenuModifier")
        if let firstArg = syntax.unlabeledArgument(at: 0),
           let menu = ViewReference(syntax: firstArg.expression) {
            self = .documentBrowserContextMenu(menu: menu)
            return
        }
        #endif

        throw ModifierParseError.noMatchingVariant(modifier: "DocumentBrowserContextMenuModifier", errors: [])
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS)
        DocumentBrowserContextMenuModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(iOS)
private struct DocumentBrowserContextMenuModifierBody<Content: View>: View {
    let modifier: DocumentBrowserContextMenuModifier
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
            case .documentBrowserContextMenu(let menu):
                if #available(iOS 18.1, *) {
                    content.documentBrowserContextMenu { _ in
                        propagated(menu)
                    }
                } else {
                    content
                }
            }
        }
    }
}
#endif

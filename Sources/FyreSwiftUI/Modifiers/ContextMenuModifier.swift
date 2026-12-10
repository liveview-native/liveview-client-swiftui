import SwiftUI
import SwiftSyntax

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

    public init(syntax: FunctionCallExprSyntax) throws {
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
        switch self {
        case .menuItems(let menuItems):
            _content.contextMenu { menuItems }
        case .menuItemsWithPreview(let menuItems, let preview):
            #if !os(watchOS)
            _content.contextMenu(menuItems: { menuItems }, preview: { preview })
            #else
            let _ = preview
            _content.contextMenu { menuItems }
            #endif
        }
    }
}
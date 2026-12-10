import SwiftUI
import SwiftSyntax

/// Toolbar modifier dispatching `<ToolbarItem>`, `<ToolbarItemGroup>`, `<ToolbarTitleMenu>`,
/// and plain view children via ``FyreToolbarContent`` / ``FyreCustomizableToolbarContent``.
///
/// ## Usage
/// ```html
/// <NavigationStack style="toolbar(content: toolbarContent)">
///     <ToolbarItem template="toolbarContent" placement="primaryAction">
///         <Button><Text>Action</Text></Button>
///     </ToolbarItem>
/// </NavigationStack>
/// ```
@MainActor
public enum ToolbarModifier: @unchecked Sendable {
    case content(content: ViewReference)
    case customizable(id: String, content: ViewReference)
}

extension ToolbarModifier: RuntimeViewModifier {
    public static var baseName: String { "toolbar" }

    public init(syntax: FunctionCallExprSyntax) throws {
        if let id = syntax.argument(named: "id").flatMap({ String(syntax: $0.expression) }),
           let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) })
        {
            self = .customizable(id: id, content: content)
            return
        }

        if let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .content(content: content)
            return
        }

        if let content = syntax.unlabeledArgument(at: 0).flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .content(content: content)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "ToolbarModifier", errors: [])
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .content(let toolbarContent):
            FyreToolbarModifierHost(
                content: _content,
                reference: toolbarContent.reference,
                toolbarID: nil
            )
        case .customizable(let id, let toolbarContent):
            FyreToolbarModifierHost(
                content: _content,
                reference: toolbarContent.reference,
                toolbarID: id
            )
        }
    }
}

@MainActor
private struct FyreToolbarModifierHost<Content: View>: View {
    let content: Content
    let reference: String?
    let toolbarID: String?

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var resolvedNode: FyreNode? {
        node ?? fyreContext.node
    }

    private var resolvedSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    var body: some View {
        if let toolbarID {
            content.toolbar(id: toolbarID) {
                FyreCustomizableToolbarContent(
                    reference: reference,
                    node: resolvedNode,
                    session: resolvedSession
                )
            }
        } else {
            content.toolbar {
                FyreToolbarContent(
                    reference: reference,
                    node: resolvedNode,
                    session: resolvedSession
                )
            }
        }
    }
}

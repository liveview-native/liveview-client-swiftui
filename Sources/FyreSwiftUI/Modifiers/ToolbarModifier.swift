import SwiftUI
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

    public init(syntax: ModifierCall) throws {
        if let idArg = syntax.argument(named: "id") {
            try syntax.validateArguments(
                allowedLabels: ["id", "content"],
                maxUnlabeled: 0,
                modifier: "ToolbarModifier"
            )
            guard let id = String(syntax: idArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ToolbarModifier",
                    argument: "id",
                    reason: "expected a String literal"
                )
            }
            guard let contentArg = syntax.argument(named: "content") else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ToolbarModifier", argument: "content")
            }
            guard let content = ViewReference(syntax: contentArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ToolbarModifier",
                    argument: "content",
                    reason: "expected a template slot identifier"
                )
            }
            self = .customizable(id: id, content: content)
            return
        }

        if let contentArg = syntax.argument(named: "content") {
            try syntax.validateArguments(
                allowedLabels: ["content"],
                maxUnlabeled: 0,
                modifier: "ToolbarModifier"
            )
            guard let content = ViewReference(syntax: contentArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ToolbarModifier",
                    argument: "content",
                    reason: "expected a template slot identifier"
                )
            }
            self = .content(content: content)
            return
        }

        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "ToolbarModifier"
        )
        guard let contentArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ToolbarModifier", argument: "content")
        }
        guard let content = ViewReference(syntax: contentArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ToolbarModifier",
                argument: "content",
                reason: "expected a template slot identifier"
            )
        }
        self = .content(content: content)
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

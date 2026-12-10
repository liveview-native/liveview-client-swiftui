import SwiftUI

/// ContentToolbar modifier dispatching `<ToolbarItem>`, `<ToolbarItemGroup>`, `<ToolbarTitleMenu>`,
/// and plain view children via ``FyreToolbarContent``.
///
/// ## Usage
/// ```html
/// <NavigationStack style="contentToolbar(for: .tabViewSidebar, content: toolbarContent)">
///     <ToolbarItem template="toolbarContent" placement="primaryAction">
///         <Button><Text>Action</Text></Button>
///     </ToolbarItem>
/// </NavigationStack>
/// ```
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
@MainActor
public enum ContentToolbarModifier: @unchecked Sendable {
    case contentToolbar(for: ContentToolbarPlacement, content: ViewReference)
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
extension ContentToolbarModifier: RuntimeViewModifier {
    public static var baseName: String { "contentToolbar" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["for", "content"], maxUnlabeled: 0, modifier: "ContentToolbarModifier")
        guard let placement = syntax.argument(named: "for").flatMap({ ContentToolbarPlacement(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContentToolbarModifier", argument: "for")
        }
        guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContentToolbarModifier", argument: "content")
        }
        self = .contentToolbar(for: placement, content: content)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .contentToolbar(for: let placement, content: let toolbarContent):
            FyreContentToolbarModifierHost(
                content: _content,
                placement: placement,
                reference: toolbarContent.reference
            )
        }
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
@MainActor
private struct FyreContentToolbarModifierHost<Content: View>: View {
    let content: Content
    let placement: ContentToolbarPlacement
    let reference: String?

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
        content.contentToolbar(for: placement) {
            FyreToolbarContent(
                reference: reference,
                node: resolvedNode,
                session: resolvedSession
            )
        }
    }
}
#endif

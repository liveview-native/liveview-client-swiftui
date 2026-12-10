import SwiftUI
/// Modifier for `tabViewBottomAccessory` (iOS 26.0+).
#if os(iOS)
public enum TabViewBottomAccessoryModifier: @unchecked Sendable {
    case tabViewBottomAccessory(content: ViewReference)
}

extension TabViewBottomAccessoryModifier: RuntimeViewModifier {
    public static var baseName: String { "tabViewBottomAccessory" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["content"],
            maxUnlabeled: 0,
            modifier: "TabViewBottomAccessoryModifier"
        )
        guard let contentArg = syntax.argument(named: "content") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TabViewBottomAccessoryModifier", argument: "content")
        }
        guard let content = ViewReference(syntax: contentArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TabViewBottomAccessoryModifier",
                argument: "content",
                reason: "expected a template slot identifier"
            )
        }
        self = .tabViewBottomAccessory(content: content)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .tabViewBottomAccessory(content: let content):
            if #available(iOS 26.0, *) {
                TabViewBottomAccessoryHost(accessoryContent: content, content: _content)
            } else {
                _content
            }
        }
    }
}

@available(iOS 26.0, *)
private struct TabViewBottomAccessoryHost<Content: View>: View {
    let accessoryContent: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let boundContext = activeNode.map { fyreContext.withNode($0) } ?? fyreContext

        content.tabViewBottomAccessory {
            accessoryContent
                .environment(activeNode)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreStackAxis, nil)
        }
    }
}
#endif

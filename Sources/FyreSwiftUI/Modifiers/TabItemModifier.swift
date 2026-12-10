import SwiftUI
/// Modifier for setting tab item label.
///
/// Usage:
/// ```html
/// <text modifiers="tabItem(tabLabel)">
///     Content
///     <label template="tabLabel">
///         <text template="title">Tab</text>
///         <image template="icon" systemname="star"/>
///     </label>
/// </text>
/// ```
public enum TabItemModifier: @unchecked Sendable {
    case tabItem(ViewReference)
}

extension TabItemModifier: RuntimeViewModifier {
    public static var baseName: String { "tabItem" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TabItemModifier"
        )
        guard let labelArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TabItemModifier", argument: "label")
        }
        guard let label = ViewReference(syntax: labelArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TabItemModifier",
                argument: "label",
                reason: "expected a template slot identifier"
            )
        }
        self = .tabItem(label)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .tabItem(let label):
            TabItemHost(label: label, content: _content)
        }
    }
}

private struct TabItemHost<Content: View>: View {
    let label: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let boundContext = activeNode.map { fyreContext.withNode($0) } ?? fyreContext

        content.tabItem {
            label
                .environment(activeNode)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreStackAxis, nil)
        }
    }
}

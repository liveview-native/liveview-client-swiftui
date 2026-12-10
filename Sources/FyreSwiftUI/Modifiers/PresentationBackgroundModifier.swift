import SwiftUI
/// Modifier for setting presentation background.
///
/// Usage:
/// ```html
/// <vstack modifiers="presentationBackground(.blue)">...</vstack>
/// <vstack modifiers="presentationBackground(.ultraThinMaterial)">...</vstack>
/// <vstack modifiers="presentationBackground(content: bgView)">...</vstack>
/// ```
public enum PresentationBackgroundModifier: @unchecked Sendable {
    case presentationBackgroundStyle(AnyShapeStyle)
    case presentationBackgroundContent(alignment: Alignment, content: ViewReference)
}

extension PresentationBackgroundModifier: RuntimeViewModifier {
    public static var baseName: String { "presentationBackground" }

    public init(syntax: ModifierCall) throws {
        // Try content-based variant first
        if let contentArg = syntax.argument(named: "content") {
            try syntax.validateArguments(
                allowedLabels: ["alignment", "content"],
                maxUnlabeled: 0,
                modifier: "PresentationBackgroundModifier"
            )
            guard let content = ViewReference(syntax: contentArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "PresentationBackgroundModifier",
                    argument: "content",
                    reason: "expected a template slot identifier"
                )
            }
            let alignment: Alignment = try syntax.parseDefaultArgument(
                named: "alignment",
                default: .center,
                modifier: "PresentationBackgroundModifier"
            )
            self = .presentationBackgroundContent(alignment: alignment, content: content)
            return
        }

        // Try style-based variant
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "PresentationBackgroundModifier"
        )
        guard let styleArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "PresentationBackgroundModifier", argument: "style")
        }
        guard let style = AnyShapeStyle(syntax: styleArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PresentationBackgroundModifier",
                argument: "style",
                reason: "could not parse '\(styleArg.expression.boundedDescription())' as ShapeStyle"
            )
        }
        self = .presentationBackgroundStyle(style)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .presentationBackgroundStyle(let style):
            _content.presentationBackground(style)
        case .presentationBackgroundContent(alignment: let alignment, content: let content):
            PresentationBackgroundContentHost(alignment: alignment, backgroundContent: content, content: _content)
        }
    }
}

private struct PresentationBackgroundContentHost<Content: View>: View {
    let alignment: Alignment
    let backgroundContent: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let boundContext = activeNode.map { fyreContext.withNode($0) } ?? fyreContext

        content.presentationBackground(alignment: alignment) {
            backgroundContent
                .environment(activeNode)
                .environment(\.fyreContext, boundContext)
                .environment(\.fyreStackAxis, nil)
        }
    }
}

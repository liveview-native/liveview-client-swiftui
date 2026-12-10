import SwiftUI
/// Modifier for adding scene-aware padding.
///
/// Usage:
/// ```html
/// <vstack modifiers="scenePadding()">...</vstack>
/// <vstack modifiers="scenePadding(.horizontal)">...</vstack>
/// <vstack modifiers="scenePadding(.all)">...</vstack>
/// ```
public enum ScenePaddingModifier: @unchecked Sendable {
    case scenePadding(Edge.Set)
}

extension ScenePaddingModifier: RuntimeViewModifier {
    public static var baseName: String { "scenePadding" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "ScenePaddingModifier"
        )
        let edges: Edge.Set = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "edges",
            default: .all,
            modifier: "ScenePaddingModifier"
        )
        self = .scenePadding(edges)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .scenePadding(let edges):
            _content.scenePadding(edges)
        }
    }
}

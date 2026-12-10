import SwiftUI

/// Modifier for setting the content transition.
///
/// Usage:
/// ```html
/// <text modifiers="contentTransition(.opacity)">Hello</text>
/// <text modifiers="contentTransition(.interpolate)">Counter</text>
/// <text modifiers="contentTransition(.symbolEffect)">Symbol</text>
/// ```
public enum ContentTransitionModifier: @unchecked Sendable {
    case contentTransition(ContentTransition)
}

extension ContentTransitionModifier: RuntimeViewModifier {
    public static var baseName: String { "contentTransition" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "ContentTransitionModifier")
        guard let transition = syntax.unlabeledArgument(at: 0).flatMap({ ContentTransition(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContentTransitionModifier", argument: "transition")
        }
        self = .contentTransition(transition)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .contentTransition(let transition):
            _content.contentTransition(transition)
        }
    }
}

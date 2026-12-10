import SwiftUI
/// Modifier for applying transitions to views.
///
/// Usage:
/// ```html
/// <vstack modifiers="transition(.opacity)">
/// <vstack modifiers="transition(.slide)">
/// <vstack modifiers="transition(.scale)">
/// ```
public enum TransitionModifier: @unchecked Sendable {
    case transition(AnyTransition)
}

extension TransitionModifier: RuntimeViewModifier {
    public static var baseName: String { "transition" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TransitionModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TransitionModifier", argument: "transition")
        }
        guard let value = AnyTransition(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TransitionModifier",
                argument: "transition",
                reason: "could not parse '\(arg.expression.boundedDescription())' as AnyTransition"
            )
        }
        self = .transition(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .transition(let transition):
            _content.transition(transition)
        }
    }
}

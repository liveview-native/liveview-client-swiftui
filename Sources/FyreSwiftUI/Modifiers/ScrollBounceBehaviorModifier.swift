import SwiftUI
/// Modifier for controlling scroll bounce behavior.
///
/// Usage:
/// ```html
/// <scrollview modifiers="scrollBounceBehavior(.always)">...</scrollview>
/// <scrollview modifiers="scrollBounceBehavior(.basedOnSize)">...</scrollview>
/// <scrollview modifiers="scrollBounceBehavior(.automatic, axes: .horizontal)">...</scrollview>
/// ```
@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
public enum ScrollBounceBehaviorModifier: @unchecked Sendable {
    case scrollBounceBehavior(ScrollBounceBehavior, axes: Axis.Set)
}

@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
extension ScrollBounceBehaviorModifier: RuntimeViewModifier {
    public static var baseName: String { "scrollBounceBehavior" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["axes"],
            maxUnlabeled: 1,
            modifier: "ScrollBounceBehaviorModifier"
        )
        guard let firstArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ScrollBounceBehaviorModifier", argument: "behavior")
        }
        guard let behavior = ScrollBounceBehavior(syntax: firstArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollBounceBehaviorModifier",
                argument: "behavior",
                reason: "could not parse '\(firstArg.expression.boundedDescription())' as ScrollBounceBehavior"
            )
        }
        let axes: Axis.Set = try syntax.parseDefaultArgument(
            named: "axes",
            default: [.vertical],
            modifier: "ScrollBounceBehaviorModifier"
        )
        self = .scrollBounceBehavior(behavior, axes: axes)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .scrollBounceBehavior(let behavior, axes: let axes):
            _content.scrollBounceBehavior(behavior, axes: axes)
        }
    }
}

import SwiftUI
/// Modifier for controlling scroll target/snapping behavior.
/// Usage: .scrollTargetBehavior(.paging) or .scrollTargetBehavior(.viewAligned)
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum ScrollTargetBehaviorModifier: @unchecked Sendable {
    case scrollTargetBehavior(AnyScrollTargetBehavior)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ScrollTargetBehaviorModifier: RuntimeViewModifier {
    public static var baseName: String { "scrollTargetBehavior" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "ScrollTargetBehaviorModifier"
        )
        guard let firstArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ScrollTargetBehaviorModifier", argument: "behavior")
        }
        guard let behavior = AnyScrollTargetBehavior(syntax: firstArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollTargetBehaviorModifier",
                argument: "behavior",
                reason: "could not parse '\(firstArg.expression.boundedDescription())' as ScrollTargetBehavior"
            )
        }
        self = .scrollTargetBehavior(behavior)
    }
    
    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .scrollTargetBehavior(let behavior):
            _content.scrollTargetBehavior(behavior)
        }
    }
}

import SwiftUI
#if os(macOS) || os(tvOS) || os(visionOS)
/// Modifier for controlling pointer visibility.
///
/// Usage:
/// ```html
/// <vstack modifiers="pointerVisibility(.hidden)">...</vstack>
/// <vstack modifiers="pointerVisibility(.visible)">...</vstack>
/// <vstack modifiers="pointerVisibility(.automatic)">...</vstack>
/// ```
public enum PointerVisibilityModifier: @unchecked Sendable {
    case pointerVisibility(Visibility)
}

extension PointerVisibilityModifier: RuntimeViewModifier {
    public static var baseName: String { "pointerVisibility" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "PointerVisibilityModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "PointerVisibilityModifier", argument: "visibility")
        }
        guard let visibility = Visibility(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PointerVisibilityModifier",
                argument: "visibility",
                reason: "could not parse '\(arg.expression.boundedDescription())' as Visibility"
            )
        }
        self = .pointerVisibility(visibility)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .pointerVisibility(let visibility):
            #if os(macOS)
            _content.pointerVisibility(visibility)
            #else
            let _ = visibility
            _content
            #endif
        }
    }
}
#endif

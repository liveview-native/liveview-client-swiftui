import SwiftUI
/// Modifier for setting text truncation mode.
///
/// Usage:
/// ```html
/// <text modifiers="truncationMode(.head)">
/// <text modifiers="truncationMode(.middle)">
/// <text modifiers="truncationMode(.tail)">
/// ```
public enum TruncationModeModifier: @unchecked Sendable {
    case truncationMode(Text.TruncationMode)
}

extension TruncationModeModifier: RuntimeViewModifier {
    public static var baseName: String { "truncationMode" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TruncationModeModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TruncationModeModifier", argument: "mode")
        }
        guard let mode = Text.TruncationMode(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TruncationModeModifier",
                argument: "mode",
                reason: "could not parse '\(arg.expression.boundedDescription())' as Text.TruncationMode"
            )
        }
        self = .truncationMode(mode)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .truncationMode(let mode):
            _content.truncationMode(mode)
        }
    }
}

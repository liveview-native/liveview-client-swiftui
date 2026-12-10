import SwiftUI
/// Modifier for controlling text selection behavior.
///
/// Usage:
/// ```html
/// <text modifiers="textSelection(.enabled)">Selectable text</text>
/// <text modifiers="textSelection(.disabled)">Non-selectable text</text>
/// ```
public enum TextSelectionModifier: @unchecked Sendable {
    case textSelectionEnabled
    case textSelectionDisabled
}

extension TextSelectionModifier: RuntimeViewModifier {
    public static var baseName: String { "textSelection" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TextSelectionModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TextSelectionModifier", argument: "selectability")
        }
        guard let selectability = TextSelectabilityValue(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TextSelectionModifier",
                argument: "selectability",
                reason: "could not parse '\(arg.expression.boundedDescription())' as TextSelectability"
            )
        }
        switch selectability {
        case .enabled: self = .textSelectionEnabled
        case .disabled: self = .textSelectionDisabled
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        switch self {
        case .textSelectionEnabled:
            _content.textSelection(.enabled)
        case .textSelectionDisabled:
            _content.textSelection(.disabled)
        }
        #else
        _content
        #endif
    }
}

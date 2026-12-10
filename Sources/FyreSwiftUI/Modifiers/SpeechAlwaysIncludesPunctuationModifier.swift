import SwiftUI
/// Modifier for configuring VoiceOver to always include punctuation.
///
/// Usage:
/// ```html
/// <text modifiers="speechAlwaysIncludesPunctuation()">Hello, World!</text>
/// <text modifiers="speechAlwaysIncludesPunctuation(true)">Hello, World!</text>
/// <text modifiers="speechAlwaysIncludesPunctuation(false)">Hello, World!</text>
/// ```
public enum SpeechAlwaysIncludesPunctuationModifier: @unchecked Sendable {
    case speechAlwaysIncludesPunctuation(Bool)
}

extension SpeechAlwaysIncludesPunctuationModifier: RuntimeViewModifier {
    public static var baseName: String { "speechAlwaysIncludesPunctuation" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SpeechAlwaysIncludesPunctuationModifier"
        )
        let value: Bool = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "value",
            default: true,
            modifier: "SpeechAlwaysIncludesPunctuationModifier"
        )
        self = .speechAlwaysIncludesPunctuation(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .speechAlwaysIncludesPunctuation(let value):
            _content.speechAlwaysIncludesPunctuation(value)
        }
    }
}

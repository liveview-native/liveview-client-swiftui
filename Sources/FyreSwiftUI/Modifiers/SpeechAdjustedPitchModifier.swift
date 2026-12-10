import SwiftUI
/// Modifier for adjusting the speech pitch for VoiceOver.
///
/// Usage:
/// ```html
/// <text modifiers="speechAdjustedPitch(0.5)">Higher pitch</text>
/// <text modifiers="speechAdjustedPitch(-0.5)">Lower pitch</text>
/// ```
public enum SpeechAdjustedPitchModifier: @unchecked Sendable {
    case speechAdjustedPitch(Double)
}

extension SpeechAdjustedPitchModifier: RuntimeViewModifier {
    public static var baseName: String { "speechAdjustedPitch" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SpeechAdjustedPitchModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SpeechAdjustedPitchModifier", argument: "value")
        }
        guard let value = Double(finiteSyntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SpeechAdjustedPitchModifier",
                argument: "value",
                reason: "value must be a finite Double"
            )
        }
        self = .speechAdjustedPitch(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .speechAdjustedPitch(let value):
            _content.speechAdjustedPitch(value)
        }
    }
}

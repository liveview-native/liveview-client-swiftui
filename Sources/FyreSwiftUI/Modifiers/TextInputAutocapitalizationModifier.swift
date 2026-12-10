import SwiftUI

/// Modifier for setting text input autocapitalization behavior.
///
/// Usage:
/// ```html
/// <textfield modifiers="textInputAutocapitalization(.never)">
/// <textfield modifiers="textInputAutocapitalization(.words)">
/// <textfield modifiers="textInputAutocapitalization(.sentences)">
/// <textfield modifiers="textInputAutocapitalization(.characters)">
/// ```
#if os(iOS) || os(tvOS) || os(visionOS)
public enum TextInputAutocapitalizationModifier: @unchecked Sendable {
    case textInputAutocapitalization(TextInputAutocapitalization?)
}

extension TextInputAutocapitalizationModifier: RuntimeViewModifier {
    public static var baseName: String { "textInputAutocapitalization" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TextInputAutocapitalizationModifier"
        )
        let value: TextInputAutocapitalization? = try syntax.parseOptionalUnlabeledArgument(
            at: 0,
            name: "autocapitalization",
            modifier: "TextInputAutocapitalizationModifier"
        )
        self = .textInputAutocapitalization(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .textInputAutocapitalization(let value):
            _content.textInputAutocapitalization(value)
        }
    }
}

extension TextInputAutocapitalization: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "TextInputAutocapitalization") else {
            return nil
        }

        switch name {
        case "never":
            self = .never
        case "words":
            self = .words
        case "sentences":
            self = .sentences
        case "characters":
            self = .characters
        default:
            return nil
        }
    }
}
#endif

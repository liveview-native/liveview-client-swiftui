import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Modifier for setting autocapitalization on text fields.
/// Note: This modifier is deprecated. Use textInputAutocapitalization() instead.
///
/// Usage:
/// ```html
/// <textfield modifiers="autocapitalization(.none)">
/// <textfield modifiers="autocapitalization(.words)">
/// <textfield modifiers="autocapitalization(.sentences)">
/// <textfield modifiers="autocapitalization(.allCharacters)">
/// ```
#if os(iOS) || os(tvOS) || os(visionOS)
public enum AutocapitalizationModifier: @unchecked Sendable {
    case autocapitalization(UITextAutocapitalizationType)
}

extension AutocapitalizationModifier: RuntimeViewModifier {
    public static var baseName: String { "autocapitalization" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AutocapitalizationModifier")
        guard let value = syntax.unlabeledArgument(at: 0)
            .flatMap({ UITextAutocapitalizationType(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "AutocapitalizationModifier", argument: "style")
        }
        self = .autocapitalization(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .autocapitalization(let value):
            _content.autocapitalization(value)
        }
    }
}

extension UITextAutocapitalizationType: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "UITextAutocapitalizationType") else { return nil }

        switch name {
        case "none":
            self = .none
        case "words":
            self = .words
        case "sentences":
            self = .sentences
        case "allCharacters":
            self = .allCharacters
        default:
            return nil
        }
    }
}
#endif

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Modifier for setting the keyboard type for text fields.
///
/// Usage:
/// ```html
/// <textfield modifiers="keyboardType(.emailAddress)">
/// <textfield modifiers="keyboardType(.numberPad)">
/// <textfield modifiers="keyboardType(.phonePad)">
/// ```
#if os(iOS) || os(tvOS)
public enum KeyboardTypeModifier: @unchecked Sendable {
    case keyboardType(UIKeyboardType)
}

extension KeyboardTypeModifier: RuntimeViewModifier {
    public static var baseName: String { "keyboardType" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "KeyboardTypeModifier")
        guard let value = syntax.unlabeledArgument(at: 0)
            .flatMap({ UIKeyboardType(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "KeyboardTypeModifier", argument: "type")
        }
        self = .keyboardType(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .keyboardType(let value):
            _content.keyboardType(value)
        }
    }
}

extension UIKeyboardType: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "UIKeyboardType") else { return nil }

        switch name {
        case "default":
            self = .default
        case "asciiCapable":
            self = .asciiCapable
        case "numbersAndPunctuation":
            self = .numbersAndPunctuation
        case "URL":
            self = .URL
        case "numberPad":
            self = .numberPad
        case "phonePad":
            self = .phonePad
        case "namePhonePad":
            self = .namePhonePad
        case "emailAddress":
            self = .emailAddress
        case "decimalPad":
            self = .decimalPad
        case "twitter":
            self = .twitter
        case "webSearch":
            self = .webSearch
        case "asciiCapableNumberPad":
            self = .asciiCapableNumberPad
        default:
            return nil
        }
    }
}
#endif

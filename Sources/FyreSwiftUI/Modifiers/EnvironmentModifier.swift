import SwiftUI

/// Modifier for setting environment values.
/// Since WritableKeyPath cannot be parsed from syntax, this supports common environment values explicitly.
///
/// Usage:
/// - `.environment(\.colorScheme, .dark)`
/// - `.environment(\.layoutDirection, .rightToLeft)`
/// - `.environment(\.isEnabled, false)`
/// - `.environment(\.locale, Locale(identifier: "fr"))`
public enum EnvironmentModifier: @unchecked Sendable {
    case colorScheme(ColorScheme)
    case layoutDirection(LayoutDirection)
    case isEnabled(Bool)
}

extension EnvironmentModifier: RuntimeViewModifier {
    public static var baseName: String { "environment" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 2, modifier: "EnvironmentModifier")

        // Parse the keypath from the first argument
        guard let firstArg = syntax.unlabeledArgument(at: 0),
              case .keyPath(let root, let components) = firstArg.expression,
              (root == nil || root == "EnvironmentValues" || root == "SwiftUI.EnvironmentValues"),
              components.count == 1,
              let propertyName = components.first
        else {
            throw ModifierParseError.missingRequiredArgument(modifier: "EnvironmentModifier", argument: "keyPath")
        }

        // Get the value from the second argument
        guard let valueArg = syntax.unlabeledArgument(at: 1) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "EnvironmentModifier", argument: "value")
        }

        // Match on keypath property name and parse appropriate value
        switch propertyName {
        case "colorScheme":
            guard let value = ColorScheme(syntax: valueArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(modifier: "EnvironmentModifier", argument: "colorScheme", reason: "Expected .light or .dark")
            }
            self = .colorScheme(value)

        case "layoutDirection":
            guard let value = LayoutDirection(syntax: valueArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(modifier: "EnvironmentModifier", argument: "layoutDirection", reason: "Expected .leftToRight or .rightToLeft")
            }
            self = .layoutDirection(value)

        case "isEnabled":
            guard let value = Bool(syntax: valueArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(modifier: "EnvironmentModifier", argument: "isEnabled", reason: "Expected true or false")
            }
            self = .isEnabled(value)

        default:
            throw ModifierParseError.unsupportedEnvironmentKey(modifier: "EnvironmentModifier", key: propertyName)
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .colorScheme(let value):
            _content.environment(\.colorScheme, value)
        case .layoutDirection(let value):
            _content.environment(\.layoutDirection, value)
        case .isEnabled(let value):
            _content.environment(\.isEnabled, value)
        }
    }
}

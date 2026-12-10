#if os(macOS)
import SwiftUI

/// Generated modifier enum for MenuButtonStyleModifier modifiers.
/// Note: MenuButtonStyle is deprecated in macOS 12.3+ but still available for compatibility.
@available(macOS, deprecated: 12.3, message: "Use Menu with menuStyle instead")
public enum MenuButtonStyleModifier: @unchecked Sendable {
    case menuButtonStyle(AnyMenuButtonStyle)
}

@available(macOS, deprecated: 12.3, message: "Use Menu with menuStyle instead")
extension MenuButtonStyleModifier: RuntimeViewModifier {
    public static var baseName: String { "menuButtonStyle" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []
        do {
            try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "MenuButtonStyleModifier")
            guard let value0 = syntax.unlabeledArgument(at: 0).flatMap({ AnyMenuButtonStyle(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "MenuButtonStyleModifier", argument: "style")
            }
            self = .menuButtonStyle(value0)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "MenuButtonStyleModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .menuButtonStyle(let value0):
            value0.apply(to: _content)
        }
    }
}
#endif

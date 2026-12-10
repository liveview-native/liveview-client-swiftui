import SwiftUI

/// Modifier for controlling menu indicator visibility.
///
/// Usage:
/// ```html
/// <menu modifiers="menuIndicator(.hidden)">...</menu>
/// <menu modifiers="menuIndicator(.visible)">...</menu>
/// <menu modifiers="menuIndicator(.automatic)">...</menu>
/// ```
public enum MenuIndicatorModifier: @unchecked Sendable {
    case menuIndicator(Visibility)
}

extension MenuIndicatorModifier: RuntimeViewModifier {
    public static var baseName: String { "menuIndicator" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "MenuIndicatorModifier")
        guard let visibility = syntax.unlabeledArgument(at: 0).flatMap({ Visibility(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "MenuIndicatorModifier", argument: "visibility")
        }
        self = .menuIndicator(visibility)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .menuIndicator(let visibility):
            #if !os(watchOS)
            _content.menuIndicator(visibility)
            #else
            let _ = visibility
            _content
            #endif
        }
    }
}

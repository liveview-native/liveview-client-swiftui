import SwiftUI

/// Modifier for setting list item tint.
///
/// Usage:
/// ```html
/// <text modifiers="listItemTint(.red)">Red tint</text>
/// <text modifiers="listItemTint(.monochrome)">Monochrome</text>
/// <text modifiers="listItemTint(.fixed(.blue))">Fixed blue</text>
/// <text modifiers="listItemTint(.preferred(.green))">Preferred green</text>
/// ```
public enum ListItemTintModifier: @unchecked Sendable {
    case listItemTintColor(Color?)
    case listItemTintStyle(ListItemTint?)
}

extension ListItemTintModifier: RuntimeViewModifier {
    public static var baseName: String { "listItemTint" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "ListItemTintModifier")
        guard let arg0 = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ListItemTintModifier", argument: "tint")
        }

        if arg0.expression.isNil {
            self = .listItemTintColor(nil)
            return
        }

        // Try ListItemTint first (.monochrome, .fixed(), .preferred())
        if let tint = ListItemTint(syntax: arg0.expression) {
            self = .listItemTintStyle(tint)
            return
        }

        // Try Color
        if let color = Color(syntax: arg0.expression) {
            self = .listItemTintColor(color)
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "ListItemTintModifier",
            argument: "tint",
            reason: "expected ListItemTint, Color, or nil"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .listItemTintColor(let color):
            _content.listItemTint(color)
        case .listItemTintStyle(let tint):
            _content.listItemTint(tint)
        }
    }
}

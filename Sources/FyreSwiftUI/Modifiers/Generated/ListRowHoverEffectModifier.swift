import SwiftUI
import SwiftSyntax

/// Modifier for setting the hover effect on a list row.
///
/// Usage:
/// ```html
/// <text modifiers="listRowHoverEffect(.automatic)">
/// <text modifiers="listRowHoverEffect(.highlight)">
/// <text modifiers="listRowHoverEffect(.lift)">
/// ```
public enum ListRowHoverEffectModifier: @unchecked Sendable {
    #if os(visionOS)
    case listRowHoverEffect(SwiftUI.HoverEffect?)
    #endif
}

extension ListRowHoverEffectModifier: RuntimeViewModifier {
    public static var baseName: String { "listRowHoverEffect" }

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(visionOS)
        let value0: SwiftUI.HoverEffect? = (syntax.arguments.count > 0 ? syntax.arguments[0] : nil).flatMap({ SwiftUI.HoverEffect(syntax: $0.expression) }) ?? nil
        self = .listRowHoverEffect(value0)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "ListRowHoverEffectModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(visionOS)
        switch self {
        case .listRowHoverEffect(let value0):
            _content.listRowHoverEffect(value0)
        }
        #else
        _content
        #endif
    }
}

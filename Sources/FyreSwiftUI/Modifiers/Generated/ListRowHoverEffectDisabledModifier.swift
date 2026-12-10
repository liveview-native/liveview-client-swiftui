import SwiftUI
import SwiftSyntax

/// Modifier for disabling the hover effect on a list row.
///
/// Usage:
/// ```html
/// <text modifiers="listRowHoverEffectDisabled()">
/// <text modifiers="listRowHoverEffectDisabled(true)">
/// <text modifiers="listRowHoverEffectDisabled(false)">
/// ```
public enum ListRowHoverEffectDisabledModifier: @unchecked Sendable {
    #if os(visionOS)
    case listRowHoverEffectDisabled(Swift.Bool)
    #endif
}

extension ListRowHoverEffectDisabledModifier: RuntimeViewModifier {
    public static var baseName: String { "listRowHoverEffectDisabled" }

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(visionOS)
        let value0: Swift.Bool = (syntax.arguments.count > 0 ? syntax.arguments[0] : nil).flatMap({ Swift.Bool(syntax: $0.expression) }) ?? true
        self = .listRowHoverEffectDisabled(value0)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "ListRowHoverEffectDisabledModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(visionOS)
        switch self {
        case .listRowHoverEffectDisabled(let value0):
            _content.listRowHoverEffectDisabled(value0)
        }
        #else
        _content
        #endif
    }
}

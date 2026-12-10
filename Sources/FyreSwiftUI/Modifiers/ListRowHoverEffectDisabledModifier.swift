import SwiftUI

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

    public init(syntax: ModifierCall) throws {
        #if os(visionOS)
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "ListRowHoverEffectDisabledModifier")
        let value0: Swift.Bool = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "disabled", default: true, modifier: "ListRowHoverEffectDisabledModifier")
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

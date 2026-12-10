import SwiftUI

/// Modifier for disabling the focus effect.
///
/// Usage:
/// ```html
/// <button modifiers="focusEffectDisabled()">No Focus Effect</button>
/// <button modifiers="focusEffectDisabled(true)">No Focus Effect</button>
/// <button modifiers="focusEffectDisabled(false)">Has Focus Effect</button>
/// ```
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum FocusEffectDisabledModifier: @unchecked Sendable {
    case focusEffectDisabled(Bool)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension FocusEffectDisabledModifier: RuntimeViewModifier {
    public static var baseName: String { "focusEffectDisabled" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "FocusEffectDisabledModifier")
        let disabled: Bool = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "disabled", default: true, modifier: "FocusEffectDisabledModifier")
        self = .focusEffectDisabled(disabled)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .focusEffectDisabled(let disabled):
            _content.focusEffectDisabled(disabled)
        }
    }
}
#endif

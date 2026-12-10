import SwiftUI

/// Modifier for applying hover effects on supported platforms.
///
/// Usage:
/// ```html
/// <button modifiers="hoverEffect()">...</button>
/// <button modifiers="hoverEffect(.highlight)">...</button>
/// <button modifiers="hoverEffect(.lift, isEnabled: true)">...</button>
/// ```
#if os(iOS) || os(tvOS) || os(visionOS)
@available(iOS 13.4, tvOS 16.0, *)
public enum HoverEffectModifier: @unchecked Sendable {
    case hoverEffect(HoverEffect, isEnabled: Bool)
}

@available(iOS 13.4, tvOS 16.0, *)
extension HoverEffectModifier: RuntimeViewModifier {
    public static var baseName: String { "hoverEffect" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["isEnabled"], maxUnlabeled: 1, modifier: "HoverEffectModifier")
        let effect: HoverEffect = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "effect", default: .automatic, modifier: "HoverEffectModifier")
        let isEnabled: Bool = try syntax.parseDefaultArgument(named: "isEnabled", default: true, modifier: "HoverEffectModifier")
        self = .hoverEffect(effect, isEnabled: isEnabled)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .hoverEffect(let effect, let isEnabled):
            // Keep a single view branch (preserving child `@State` across `isEnabled` toggles)
            // while invoking the concrete `View.hoverEffect(_: HoverEffect)` overload so Xcode 27
            // does not emit a missing `HoverEffect : CustomHoverEffect` witness table reference
            // (`_$s7SwiftUI11HoverEffectVAA06CustomcD0AAWP`) on iOS/tvOS Simulator runtimes.
            applyConcreteHoverEffect(_content.hoverEffect, effect)
                .hoverEffectDisabled(!isEnabled)
        }
    }
}

/// Disambiguates `View.hoverEffect(_ effect: HoverEffect)` from the newer
/// 2-parameter `hoverEffect(_: some CustomHoverEffect, isEnabled:)` overload
/// so binaries built with Xcode 27 SDK run cleanly on iOS 18 runtimes.
@MainActor
private func applyConcreteHoverEffect<R: View>(_ apply: (HoverEffect) -> R, _ effect: HoverEffect) -> R {
    apply(effect)
}
#endif

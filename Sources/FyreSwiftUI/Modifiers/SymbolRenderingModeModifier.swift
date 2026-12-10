import SwiftUI
/// Modifier for setting symbol rendering mode.
///
/// Usage:
/// ```html
/// <image systemname="star.fill" modifiers="symbolRenderingMode(.hierarchical)">
/// <image systemname="star.fill" modifiers="symbolRenderingMode(.multicolor)">
/// ```
public enum SymbolRenderingModeModifier: @unchecked Sendable {
    case symbolRenderingMode(SymbolRenderingMode?)
}

extension SymbolRenderingModeModifier: RuntimeViewModifier {
    public static var baseName: String { "symbolRenderingMode" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SymbolRenderingModeModifier"
        )
        let mode: SymbolRenderingMode? = try syntax.parseOptionalUnlabeledArgument(
            at: 0,
            name: "mode",
            modifier: "SymbolRenderingModeModifier"
        )
        self = .symbolRenderingMode(mode)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .symbolRenderingMode(let mode):
            _content.symbolRenderingMode(mode)
        }
    }
}

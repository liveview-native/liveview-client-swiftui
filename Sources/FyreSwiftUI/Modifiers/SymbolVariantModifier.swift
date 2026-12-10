import SwiftUI
/// Modifier for setting symbol variant.
///
/// Usage:
/// ```html
/// <image systemname="star" modifiers="symbolVariant(.fill)">
/// <image systemname="star" modifiers="symbolVariant(.circle)">
/// ```
public enum SymbolVariantModifier: @unchecked Sendable {
    case symbolVariant(SymbolVariants)
}

extension SymbolVariantModifier: RuntimeViewModifier {
    public static var baseName: String { "symbolVariant" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SymbolVariantModifier"
        )
        guard let arg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SymbolVariantModifier", argument: "variant")
        }
        guard let variant = SymbolVariants(syntax: arg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SymbolVariantModifier",
                argument: "variant",
                reason: "could not parse '\(arg.expression.boundedDescription())' as SymbolVariants"
            )
        }
        self = .symbolVariant(variant)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .symbolVariant(let variant):
            _content.symbolVariant(variant)
        }
    }
}

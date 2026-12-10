import SwiftUI
import Symbols
import FyreBridge

/// Modifier for adding symbol effect animations to SF Symbol images.
///
/// Usage:
/// ```html
/// <!-- Indefinite effect (continuous animation) -->
/// <image systemname="wifi" modifiers="symbolEffect(.variableColor, isActive: $animating)" />
/// <image systemname="bell" modifiers="symbolEffect(.bounce, options: .repeating, isActive: $active)" />
///
/// <!-- Discrete effect (triggered by value change) -->
/// <image systemname="star.fill" modifiers="symbolEffect(.bounce, value: count)" />
/// <image systemname="heart.fill" modifiers="symbolEffect(.pulse, options: .speed(2), value: likes)" />
///
/// <!-- Effect variants -->
/// <image systemname="wifi" modifiers="symbolEffect(.variableColor.iterative)" />
/// <image systemname="arrow.up" modifiers="symbolEffect(.bounce.up)" />
/// <image systemname="star" modifiers="symbolEffect(.scale.up, isActive: $highlighted)" />
/// ```
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum SymbolEffectModifier: @unchecked Sendable {
    /// Indefinite effect controlled by a reactive `$attribute` binding
    case effectOptionsIsActive(AnySymbolEffect, options: SymbolEffectOptions, isActiveAttribute: String)
    /// Indefinite effect controlled by a static Bool literal (`isActive: true` / `isActive: false`)
    case effectOptionsStaticActive(AnySymbolEffect, options: SymbolEffectOptions, isActive: Bool)
    /// Discrete effect triggered by value attribute changes
    case effectOptionsValue(AnySymbolEffect, options: SymbolEffectOptions, valueAttribute: String)
    /// Simple indefinite effect (always active)
    case effectOptions(AnySymbolEffect, options: SymbolEffectOptions)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension SymbolEffectModifier: RuntimeViewModifier {
    public static var baseName: String { "symbolEffect" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []

        do {
            try syntax.validateArguments(
                allowedLabels: ["options", "isActive", "value"],
                maxUnlabeled: 1,
                modifier: "SymbolEffectModifier"
            )

            guard let effectArg = syntax.unlabeledArgument(at: 0),
                  let effect = AnySymbolEffect(syntax: effectArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SymbolEffectModifier", argument: "effect")
            }

            let options: SymbolEffectOptions = try syntax.parseDefaultArgument(
                named: "options",
                default: .default,
                modifier: "SymbolEffectModifier"
            )

            let isActiveArg = syntax.argument(named: "isActive")
            let valueArg = syntax.argument(named: "value")

            if isActiveArg != nil && valueArg != nil {
                throw ModifierParseError.invalidArguments(
                    modifier: "SymbolEffectModifier",
                    variant: "symbolEffect",
                    expectedTypes: "specify either isActive or value, not both"
                )
            }

            // Check for isActive: $attribute binding or Bool literal
            if let isActiveArg {
                if let binding = NodeBinding<Bool>(syntax: isActiveArg.expression) {
                    self = .effectOptionsIsActive(effect, options: options, isActiveAttribute: binding.attributeName)
                    return
                } else if let boolValue = Bool(syntax: isActiveArg.expression) {
                    self = .effectOptionsStaticActive(effect, options: options, isActive: boolValue)
                    return
                } else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "SymbolEffectModifier",
                        argument: "isActive",
                        reason: "expected $binding or Bool literal"
                    )
                }
            }

            // Check for value: attribute trigger
            if let valueArg {
                if let binding = NodeBinding<String>(syntax: valueArg.expression) {
                    self = .effectOptionsValue(effect, options: options, valueAttribute: binding.attributeName)
                    return
                } else if let attributeName = valueArg.expression.identifierName {
                    self = .effectOptionsValue(effect, options: options, valueAttribute: attributeName)
                    return
                } else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "SymbolEffectModifier",
                        argument: "value",
                        reason: "expected attribute identifier or $binding"
                    )
                }
            }

            // No isActive or value - default to simple effect (always active)
            self = .effectOptions(effect, options: options)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "SymbolEffectModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .effectOptionsIsActive(let effect, let options, let isActiveAttribute):
            SymbolEffectIsActiveBody(effect: effect, options: options, attributeName: isActiveAttribute, content: _content)
        case .effectOptionsStaticActive(let effect, let options, let isActive):
            effect.applyIndefinite(to: _content, options: options, isActive: isActive)
        case .effectOptionsValue(let effect, let options, let valueAttribute):
            SymbolEffectValueBody(effect: effect, options: options, attributeName: valueAttribute, content: _content)
        case .effectOptions(let effect, let options):
            effect.applyIndefinite(to: _content, options: options, isActive: true)
        }
    }
}

/// Helper view for isActive-based symbol effects
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct SymbolEffectIsActiveBody<Content: View>: View {
    let effect: AnySymbolEffect
    let options: SymbolEffectOptions
    let attributeName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        if let activeNode {
            let raw = activeNode.attributes[attributeName]
            let isActive = raw != nil && raw != "false" && raw != "0"
            effect.applyIndefinite(to: content, options: options, isActive: isActive)
        } else {
            content
        }
    }
}

/// Helper view for value-triggered symbol effects
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct SymbolEffectValueBody<Content: View>: View {
    let effect: AnySymbolEffect
    let options: SymbolEffectOptions
    let attributeName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        let activeNode = node ?? fyreContext.node
        if let activeNode {
            let value = activeNode.attributes[attributeName] ?? ""
            effect.applyDiscrete(to: content, options: options, value: value)
        } else {
            content
        }
    }
}

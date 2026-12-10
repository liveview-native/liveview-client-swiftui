import SwiftUI
import Symbols

// MARK: - SymbolEffectOptions

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension SymbolEffectOptions: SyntaxConvertible {
    private static let allowedBaseTypes = ["SymbolEffectOptions", "Symbols.SymbolEffectOptions"]

    private enum OptionTransform {
        case nonRepeating
        case repeating
        case speed(Double)
        case repeatCount(Int)
    }

    private static func isOptionsNamespace(_ base: ModifierExpr) -> Bool {
        guard let path = base.dottedIdentifierPath else { return false }
        return ModifierExpr.matchesAllowedTypePath(path, allowedTypes: Self.allowedBaseTypes)
    }

    public init?(syntax: ModifierExpr) {
        var transforms: [OptionTransform] = []
        var current: ModifierExpr = syntax

        while true {
            if case .member(let base?, let name) = current {
                // Stop peeling when `base` is `SymbolEffectOptions` (e.g., `SymbolEffectOptions.default`).
                if Self.isOptionsNamespace(base) {
                    break
                }
                switch name {
                case "nonRepeating":
                    transforms.append(.nonRepeating)
                    current = base
                    continue
                case "repeating":
                    transforms.append(.repeating)
                    current = base
                    continue
                default:
                    return nil
                }
            } else if case .call(let functionCall) = current,
                      case .member(let base?, let name) = functionCall.callee {
                // Stop peeling when `base` is `SymbolEffectOptions` (e.g., `SymbolEffectOptions.speed(2)`).
                if Self.isOptionsNamespace(base) {
                    break
                }
                switch name {
                case "speed":
                    guard functionCall.arguments.count == 1,
                          let speedArg = functionCall.unlabeledArgument(at: 0),
                          let speed = Double(positiveFiniteSyntax: speedArg.expression) else {
                        return nil
                    }
                    transforms.append(.speed(speed))
                    current = base
                    continue
                case "repeat":
                    guard functionCall.arguments.count == 1,
                          let countArg = functionCall.unlabeledArgument(at: 0),
                          let count = Int(syntax: countArg.expression),
                          count > 0 else {
                        return nil
                    }
                    transforms.append(.repeatCount(count))
                    current = base
                    continue
                default:
                    return nil
                }
            }
            break
        }

        guard var options = Self.parseBaseOption(current) else {
            return nil
        }

        for transform in transforms.reversed() {
            switch transform {
            case .nonRepeating:
                options = options.nonRepeating
            case .repeating:
                options = options.repeating
            case .speed(let speed):
                options = options.speed(speed)
            case .repeatCount(let count):
                options = options.repeat(count)
            }
        }

        self = options
    }

    private static func parseBaseOption(_ syntax: ModifierExpr) -> SymbolEffectOptions? {
        if let name = syntax.memberName(allowingBases: Self.allowedBaseTypes) {
            switch name {
            case "default": return .default
            case "nonRepeating": return .nonRepeating
            case "repeating": return .repeating
            default: return nil
            }
        }

        if case .call(let functionCall) = syntax,
           let name = functionCall.callee.memberName(allowingBases: Self.allowedBaseTypes) {
            switch name {
            case "speed":
                guard functionCall.arguments.count == 1,
                      let speedArg = functionCall.unlabeledArgument(at: 0),
                      let speed = Double(positiveFiniteSyntax: speedArg.expression) else {
                    return nil
                }
                return .speed(speed)
            case "repeat":
                guard functionCall.arguments.count == 1,
                      let countArg = functionCall.unlabeledArgument(at: 0),
                      let count = Int(syntax: countArg.expression),
                      count > 0 else {
                    return nil
                }
                return .repeat(count)
            default:
                return nil
            }
        }

        return nil
    }
}

// MARK: - AnySymbolEffect

/// A type-erased symbol effect that can store any discrete or indefinite symbol effect,
/// including multi-step modifier chains such as `.bounce.up.byLayer` or
/// `.variableColor.iterative.reversing.hideInactiveLayers`.
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum AnySymbolEffect: Sendable, Equatable {
    public enum BaseEffect: String, Sendable, Equatable {
        case bounce
        case pulse
        case variableColor
        case scale
        case breathe
        case rotate
        case wiggle
    }

    public enum EffectModifier: Sendable, Equatable {
        case up
        case down
        case wholeSymbol
        case byLayer
        case iterative
        case cumulative
        case reversing
        case nonReversing
        case hideInactiveLayers
        case dimInactiveLayers
        case plain
        case pulse
        case clockwise
        case counterClockwise
        case forward
        case backward
        case left
        case right
        case customAngle(Double)
    }

    // Discrete effects (triggered by value change)
    case bounce
    case bounceUp
    case bounceDown
    case bounceWholeSymbol
    case bounceByLayer
    case pulse
    case pulseWholeSymbol
    case pulseByLayer
    case variableColor
    case variableColorIterative
    case variableColorCumulative
    case variableColorReversing
    case variableColorHideInactiveLayers
    case variableColorDimInactiveLayers

    // Indefinite / iOS 18+ discrete+indefinite effects
    case scale
    case scaleUp
    case scaleDown
    case scaleWholeSymbol
    case scaleByLayer
    case breathe
    case breathePlain
    case breathePulse
    case rotate
    case rotateClockwise
    case rotateCounterClockwise
    case rotateWholeSymbol
    case rotateByLayer
    case wiggle
    case wiggleClockwise
    case wiggleCounterClockwise
    case wiggleForward
    case wiggleBackward
    case wiggleUp
    case wiggleDown
    case wiggleCustom(Double)  // angle in degrees

    // Multi-step or additional modifier chains (e.g., `.bounce.up.byLayer`, `.wiggle.left`, `.breathe.pulse.byLayer`)
    case composed(BaseEffect, [EffectModifier])

    /// Apply as a discrete effect triggered by value changes
    @MainActor @ViewBuilder
    func applyDiscrete<V: View, T: Equatable>(to view: V, options: SymbolEffectOptions, value: T) -> some View {
        switch self {
        case .bounce:
            view.symbolEffect(.bounce, options: options, value: value)
        case .bounceUp:
            view.symbolEffect(.bounce.up, options: options, value: value)
        case .bounceDown:
            view.symbolEffect(.bounce.down, options: options, value: value)
        case .bounceWholeSymbol:
            view.symbolEffect(.bounce.wholeSymbol, options: options, value: value)
        case .bounceByLayer:
            view.symbolEffect(.bounce.byLayer, options: options, value: value)
        case .pulse:
            view.symbolEffect(.pulse, options: options, value: value)
        case .pulseWholeSymbol:
            view.symbolEffect(.pulse.wholeSymbol, options: options, value: value)
        case .pulseByLayer:
            view.symbolEffect(.pulse.byLayer, options: options, value: value)
        case .variableColor:
            view.symbolEffect(.variableColor, options: options, value: value)
        case .variableColorIterative:
            view.symbolEffect(.variableColor.iterative, options: options, value: value)
        case .variableColorCumulative:
            view.symbolEffect(.variableColor.cumulative, options: options, value: value)
        case .variableColorReversing:
            view.symbolEffect(.variableColor.reversing, options: options, value: value)
        case .variableColorHideInactiveLayers:
            view.symbolEffect(.variableColor.hideInactiveLayers, options: options, value: value)
        case .variableColorDimInactiveLayers:
            view.symbolEffect(.variableColor.dimInactiveLayers, options: options, value: value)
        // Scale is indefinite-only (`ScaleSymbolEffect` does not conform to `DiscreteSymbolEffect`).
        case .scale, .scaleUp, .scaleDown, .scaleWholeSymbol, .scaleByLayer:
            view
        // iOS 18+ / macOS 15+ / tvOS 18+ / watchOS 11+ / visionOS 2+ discrete effects
        case .breathe:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe, options: options, value: value)
            } else {
                view
            }
        case .breathePlain:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe.plain, options: options, value: value)
            } else {
                view
            }
        case .breathePulse:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe.pulse, options: options, value: value)
            } else {
                view
            }
        case .rotate:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate, options: options, value: value)
            } else {
                view
            }
        case .rotateClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.clockwise, options: options, value: value)
            } else {
                view
            }
        case .rotateCounterClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.counterClockwise, options: options, value: value)
            } else {
                view
            }
        case .rotateWholeSymbol:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.wholeSymbol, options: options, value: value)
            } else {
                view
            }
        case .rotateByLayer:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.byLayer, options: options, value: value)
            } else {
                view
            }
        case .wiggle:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle, options: options, value: value)
            } else {
                view
            }
        case .wiggleClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.clockwise, options: options, value: value)
            } else {
                view
            }
        case .wiggleCounterClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.counterClockwise, options: options, value: value)
            } else {
                view
            }
        case .wiggleForward:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.forward, options: options, value: value)
            } else {
                view
            }
        case .wiggleBackward:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.backward, options: options, value: value)
            } else {
                view
            }
        case .wiggleUp:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.up, options: options, value: value)
            } else {
                view
            }
        case .wiggleDown:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.down, options: options, value: value)
            } else {
                view
            }
        case .wiggleCustom(let angle):
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.custom(angle: .degrees(angle)), options: options, value: value)
            } else {
                view
            }
        case .composed(let base, let modifiers):
            applyComposedDiscrete(base: base, modifiers: modifiers, to: view, options: options, value: value)
        }
    }

    /// Apply as an indefinite effect controlled by isActive
    @MainActor @ViewBuilder
    func applyIndefinite<V: View>(to view: V, options: SymbolEffectOptions, isActive: Bool) -> some View {
        switch self {
        case .bounce:
            view.symbolEffect(.bounce, options: options, isActive: isActive)
        case .bounceUp:
            view.symbolEffect(.bounce.up, options: options, isActive: isActive)
        case .bounceDown:
            view.symbolEffect(.bounce.down, options: options, isActive: isActive)
        case .bounceWholeSymbol:
            view.symbolEffect(.bounce.wholeSymbol, options: options, isActive: isActive)
        case .bounceByLayer:
            view.symbolEffect(.bounce.byLayer, options: options, isActive: isActive)
        case .pulse:
            view.symbolEffect(.pulse, options: options, isActive: isActive)
        case .pulseWholeSymbol:
            view.symbolEffect(.pulse.wholeSymbol, options: options, isActive: isActive)
        case .pulseByLayer:
            view.symbolEffect(.pulse.byLayer, options: options, isActive: isActive)
        case .variableColor:
            view.symbolEffect(.variableColor, options: options, isActive: isActive)
        case .variableColorIterative:
            view.symbolEffect(.variableColor.iterative, options: options, isActive: isActive)
        case .variableColorCumulative:
            view.symbolEffect(.variableColor.cumulative, options: options, isActive: isActive)
        case .variableColorReversing:
            view.symbolEffect(.variableColor.reversing, options: options, isActive: isActive)
        case .variableColorHideInactiveLayers:
            view.symbolEffect(.variableColor.hideInactiveLayers, options: options, isActive: isActive)
        case .variableColorDimInactiveLayers:
            view.symbolEffect(.variableColor.dimInactiveLayers, options: options, isActive: isActive)
        case .scale:
            view.symbolEffect(.scale, options: options, isActive: isActive)
        case .scaleUp:
            view.symbolEffect(.scale.up, options: options, isActive: isActive)
        case .scaleDown:
            view.symbolEffect(.scale.down, options: options, isActive: isActive)
        case .scaleWholeSymbol:
            view.symbolEffect(.scale.wholeSymbol, options: options, isActive: isActive)
        case .scaleByLayer:
            view.symbolEffect(.scale.byLayer, options: options, isActive: isActive)
        case .breathe:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe, options: options, isActive: isActive)
            } else {
                view
            }
        case .breathePlain:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe.plain, options: options, isActive: isActive)
            } else {
                view
            }
        case .breathePulse:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.breathe.pulse, options: options, isActive: isActive)
            } else {
                view
            }
        case .rotate:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate, options: options, isActive: isActive)
            } else {
                view
            }
        case .rotateClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.clockwise, options: options, isActive: isActive)
            } else {
                view
            }
        case .rotateCounterClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.counterClockwise, options: options, isActive: isActive)
            } else {
                view
            }
        case .rotateWholeSymbol:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.wholeSymbol, options: options, isActive: isActive)
            } else {
                view
            }
        case .rotateByLayer:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.rotate.byLayer, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggle:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.clockwise, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleCounterClockwise:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.counterClockwise, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleForward:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.forward, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleBackward:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.backward, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleUp:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.up, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleDown:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.down, options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggleCustom(let angle):
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(.wiggle.custom(angle: .degrees(angle)), options: options, isActive: isActive)
            } else {
                view
            }
        case .composed(let base, let modifiers):
            applyComposedIndefinite(base: base, modifiers: modifiers, to: view, options: options, isActive: isActive)
        }
    }

    // MARK: - Dynamic Composed Effect Builders

    private static func buildBounce(_ modifiers: [EffectModifier]) -> BounceSymbolEffect {
        var effect: BounceSymbolEffect = .bounce
        for modifier in modifiers {
            switch modifier {
            case .up: effect = effect.up
            case .down: effect = effect.down
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            default: break
            }
        }
        return effect
    }

    private static func buildPulse(_ modifiers: [EffectModifier]) -> PulseSymbolEffect {
        var effect: PulseSymbolEffect = .pulse
        for modifier in modifiers {
            switch modifier {
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            default: break
            }
        }
        return effect
    }

    private static func buildVariableColor(_ modifiers: [EffectModifier]) -> VariableColorSymbolEffect {
        var effect: VariableColorSymbolEffect = .variableColor
        for modifier in modifiers {
            switch modifier {
            case .iterative: effect = effect.iterative
            case .cumulative: effect = effect.cumulative
            case .reversing: effect = effect.reversing
            case .nonReversing: effect = effect.nonReversing
            case .hideInactiveLayers: effect = effect.hideInactiveLayers
            case .dimInactiveLayers: effect = effect.dimInactiveLayers
            default: break
            }
        }
        return effect
    }

    private static func buildScale(_ modifiers: [EffectModifier]) -> ScaleSymbolEffect {
        var effect: ScaleSymbolEffect = .scale
        for modifier in modifiers {
            switch modifier {
            case .up: effect = effect.up
            case .down: effect = effect.down
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            default: break
            }
        }
        return effect
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    private static func buildBreathe(_ modifiers: [EffectModifier]) -> BreatheSymbolEffect {
        var effect: BreatheSymbolEffect = .breathe
        for modifier in modifiers {
            switch modifier {
            case .plain: effect = effect.plain
            case .pulse: effect = effect.pulse
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            default: break
            }
        }
        return effect
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    private static func buildRotate(_ modifiers: [EffectModifier]) -> RotateSymbolEffect {
        var effect: RotateSymbolEffect = .rotate
        for modifier in modifiers {
            switch modifier {
            case .clockwise: effect = effect.clockwise
            case .counterClockwise: effect = effect.counterClockwise
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            default: break
            }
        }
        return effect
    }

    @available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
    private static func buildWiggle(_ modifiers: [EffectModifier]) -> WiggleSymbolEffect {
        var effect: WiggleSymbolEffect = .wiggle
        for modifier in modifiers {
            switch modifier {
            case .clockwise: effect = effect.clockwise
            case .counterClockwise: effect = effect.counterClockwise
            case .forward: effect = effect.forward
            case .backward: effect = effect.backward
            case .up: effect = effect.up
            case .down: effect = effect.down
            case .left: effect = effect.left
            case .right: effect = effect.right
            case .wholeSymbol: effect = effect.wholeSymbol
            case .byLayer: effect = effect.byLayer
            case .customAngle(let degrees): effect = effect.custom(angle: .degrees(degrees))
            default: break
            }
        }
        return effect
    }

    @MainActor @ViewBuilder
    private func applyComposedDiscrete<V: View, T: Equatable>(
        base: BaseEffect,
        modifiers: [EffectModifier],
        to view: V,
        options: SymbolEffectOptions,
        value: T
    ) -> some View {
        switch base {
        case .bounce:
            view.symbolEffect(Self.buildBounce(modifiers), options: options, value: value)
        case .pulse:
            view.symbolEffect(Self.buildPulse(modifiers), options: options, value: value)
        case .variableColor:
            view.symbolEffect(Self.buildVariableColor(modifiers), options: options, value: value)
        case .scale:
            view
        case .breathe:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildBreathe(modifiers), options: options, value: value)
            } else {
                view
            }
        case .rotate:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildRotate(modifiers), options: options, value: value)
            } else {
                view
            }
        case .wiggle:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildWiggle(modifiers), options: options, value: value)
            } else {
                view
            }
        }
    }

    @MainActor @ViewBuilder
    private func applyComposedIndefinite<V: View>(
        base: BaseEffect,
        modifiers: [EffectModifier],
        to view: V,
        options: SymbolEffectOptions,
        isActive: Bool
    ) -> some View {
        switch base {
        case .bounce:
            view.symbolEffect(Self.buildBounce(modifiers), options: options, isActive: isActive)
        case .pulse:
            view.symbolEffect(Self.buildPulse(modifiers), options: options, isActive: isActive)
        case .variableColor:
            view.symbolEffect(Self.buildVariableColor(modifiers), options: options, isActive: isActive)
        case .scale:
            view.symbolEffect(Self.buildScale(modifiers), options: options, isActive: isActive)
        case .breathe:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildBreathe(modifiers), options: options, isActive: isActive)
            } else {
                view
            }
        case .rotate:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildRotate(modifiers), options: options, isActive: isActive)
            } else {
                view
            }
        case .wiggle:
            if #available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *) {
                view.symbolEffect(Self.buildWiggle(modifiers), options: options, isActive: isActive)
            } else {
                view
            }
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension AnySymbolEffect: SyntaxConvertible {
    private static let allowedTypeForBase: [BaseEffect: [String]] = [
        .bounce: ["BounceSymbolEffect", "Symbols.BounceSymbolEffect"],
        .pulse: ["PulseSymbolEffect", "Symbols.PulseSymbolEffect"],
        .variableColor: ["VariableColorSymbolEffect", "Symbols.VariableColorSymbolEffect"],
        .scale: ["ScaleSymbolEffect", "Symbols.ScaleSymbolEffect"],
        .breathe: ["BreatheSymbolEffect", "Symbols.BreatheSymbolEffect"],
        .rotate: ["RotateSymbolEffect", "Symbols.RotateSymbolEffect"],
        .wiggle: ["WiggleSymbolEffect", "Symbols.WiggleSymbolEffect"],
    ]

    private static let allQualifiedEffectTypes: [String] = [
        "BounceSymbolEffect", "Symbols.BounceSymbolEffect",
        "PulseSymbolEffect", "Symbols.PulseSymbolEffect",
        "VariableColorSymbolEffect", "Symbols.VariableColorSymbolEffect",
        "ScaleSymbolEffect", "Symbols.ScaleSymbolEffect",
        "BreatheSymbolEffect", "Symbols.BreatheSymbolEffect",
        "RotateSymbolEffect", "Symbols.RotateSymbolEffect",
        "WiggleSymbolEffect", "Symbols.WiggleSymbolEffect",
    ]

    private static func isQualifiedEffectType(_ base: ModifierExpr) -> Bool {
        guard let path = base.dottedIdentifierPath else { return false }
        return ModifierExpr.matchesAllowedTypePath(path, allowedTypes: Self.allQualifiedEffectTypes)
    }

    private static func parseModifierName(_ name: String) -> EffectModifier? {
        switch name {
        case "up": return .up
        case "down": return .down
        case "wholeSymbol": return .wholeSymbol
        case "byLayer": return .byLayer
        case "iterative": return .iterative
        case "cumulative": return .cumulative
        case "reversing": return .reversing
        case "nonReversing": return .nonReversing
        case "hideInactiveLayers": return .hideInactiveLayers
        case "dimInactiveLayers": return .dimInactiveLayers
        case "plain": return .plain
        case "pulse": return .pulse
        case "clockwise": return .clockwise
        case "counterClockwise": return .counterClockwise
        case "forward": return .forward
        case "backward": return .backward
        case "left": return .left
        case "right": return .right
        default: return nil
        }
    }

    private static func isValidModifier(_ modifier: EffectModifier, for base: BaseEffect) -> Bool {
        switch base {
        case .bounce, .scale:
            switch modifier {
            case .up, .down, .wholeSymbol, .byLayer: return true
            default: return false
            }
        case .pulse:
            switch modifier {
            case .wholeSymbol, .byLayer: return true
            default: return false
            }
        case .variableColor:
            switch modifier {
            case .iterative, .cumulative, .reversing, .nonReversing, .hideInactiveLayers, .dimInactiveLayers:
                return true
            default:
                return false
            }
        case .breathe:
            switch modifier {
            case .plain, .pulse, .wholeSymbol, .byLayer: return true
            default: return false
            }
        case .rotate:
            switch modifier {
            case .clockwise, .counterClockwise, .wholeSymbol, .byLayer: return true
            default: return false
            }
        case .wiggle:
            switch modifier {
            case .clockwise, .counterClockwise, .forward, .backward, .up, .down, .left, .right,
                 .wholeSymbol, .byLayer, .customAngle:
                return true
            default:
                return false
            }
        }
    }

    public init?(syntax: ModifierExpr) {
        // Iteratively peel arbitrarily deep chains such as `.bounce.up.byLayer`,
        // `.variableColor.iterative.reversing.hideInactiveLayers`, or
        // `.wiggle.custom(angle: .degrees(30)).byLayer`.
        var reversedModifiers: [EffectModifier] = []
        var current: ModifierExpr = syntax

        while true {
            if case .member(let base?, let name) = current {
                if Self.isQualifiedEffectType(base) {
                    break
                }
                guard let modifier = Self.parseModifierName(name) else {
                    return nil
                }
                reversedModifiers.append(modifier)
                current = base
                continue
            } else if case .call(let functionCall) = current,
                      case .member(let base?, "custom") = functionCall.callee {
                guard functionCall.arguments.count == 1,
                      let angleArg = functionCall.argument(named: "angle") else {
                    return nil
                }
                let degrees: Double
                if let angle = Angle(syntax: angleArg.expression), angle.degrees.isFinite {
                    degrees = angle.degrees
                } else if let rawDegrees = Double(finiteSyntax: angleArg.expression) {
                    degrees = rawDegrees
                } else {
                    return nil
                }
                reversedModifiers.append(.customAngle(degrees))
                current = base
                continue
            }
            break
        }

        // Parse root base effect (implicit `.bounce` or qualified `BounceSymbolEffect.bounce`)
        guard case .member(let rootBase, let rootName) = current,
              let baseEffect = BaseEffect(rawValue: rootName) else {
            return nil
        }

        if let rootBase {
            guard let basePath = rootBase.dottedIdentifierPath,
                  let allowedTypes = Self.allowedTypeForBase[baseEffect],
                  ModifierExpr.matchesAllowedTypePath(basePath, allowedTypes: allowedTypes) else {
                return nil
            }
        }

        let modifiers = Array(reversedModifiers.reversed())
        guard modifiers.allSatisfy({ Self.isValidModifier($0, for: baseEffect) }) else {
            return nil
        }

        // Normalize 0-step and known 1-step effects to their canonical enum cases for equality compatibility.
        if modifiers.isEmpty {
            switch baseEffect {
            case .bounce: self = .bounce
            case .pulse: self = .pulse
            case .variableColor: self = .variableColor
            case .scale: self = .scale
            case .breathe: self = .breathe
            case .rotate: self = .rotate
            case .wiggle: self = .wiggle
            }
            return
        }

        if modifiers.count == 1 {
            switch (baseEffect, modifiers[0]) {
            case (.bounce, .up): self = .bounceUp; return
            case (.bounce, .down): self = .bounceDown; return
            case (.bounce, .wholeSymbol): self = .bounceWholeSymbol; return
            case (.bounce, .byLayer): self = .bounceByLayer; return
            case (.pulse, .wholeSymbol): self = .pulseWholeSymbol; return
            case (.pulse, .byLayer): self = .pulseByLayer; return
            case (.variableColor, .iterative): self = .variableColorIterative; return
            case (.variableColor, .cumulative): self = .variableColorCumulative; return
            case (.variableColor, .reversing): self = .variableColorReversing; return
            case (.variableColor, .hideInactiveLayers): self = .variableColorHideInactiveLayers; return
            case (.variableColor, .dimInactiveLayers): self = .variableColorDimInactiveLayers; return
            case (.scale, .up): self = .scaleUp; return
            case (.scale, .down): self = .scaleDown; return
            case (.scale, .wholeSymbol): self = .scaleWholeSymbol; return
            case (.scale, .byLayer): self = .scaleByLayer; return
            case (.breathe, .plain): self = .breathePlain; return
            case (.breathe, .pulse): self = .breathePulse; return
            case (.rotate, .clockwise): self = .rotateClockwise; return
            case (.rotate, .counterClockwise): self = .rotateCounterClockwise; return
            case (.rotate, .wholeSymbol): self = .rotateWholeSymbol; return
            case (.rotate, .byLayer): self = .rotateByLayer; return
            case (.wiggle, .clockwise): self = .wiggleClockwise; return
            case (.wiggle, .counterClockwise): self = .wiggleCounterClockwise; return
            case (.wiggle, .forward): self = .wiggleForward; return
            case (.wiggle, .backward): self = .wiggleBackward; return
            case (.wiggle, .up): self = .wiggleUp; return
            case (.wiggle, .down): self = .wiggleDown; return
            case (.wiggle, .customAngle(let angle)): self = .wiggleCustom(angle); return
            default: break
            }
        }

        self = .composed(baseEffect, modifiers)
    }
}

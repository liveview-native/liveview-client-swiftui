import SwiftUI

extension Animation: SyntaxConvertible {
    private enum AnimationTransform {
        case delay(Double)
        case speed(Double)
        case repeatCount(Int, autoreverses: Bool)
        case repeatForever(autoreverses: Bool)
    }

    private static func isValidAnimationBase(_ base: ModifierExpr?) -> Bool {
        guard let base else { return true }
        return base.identifierName == "Animation"
    }

    private static func parseNonNegativeFinite(_ expr: ModifierExpr) -> Double? {
        guard let value = Double(syntax: expr), value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    private static func parsePositiveFinite(_ expr: ModifierExpr) -> Double? {
        guard let value = Double(syntax: expr), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    private static func parseFinite(_ expr: ModifierExpr) -> Double? {
        guard let value = Double(syntax: expr), value.isFinite else {
            return nil
        }
        return value
    }

    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained animation modifiers like:
        // `.spring(duration: 0.5, bounce: 0.3).delay(0.1).speed(1.5)`
        // `.easeInOut(duration: 0.8).repeatForever(autoreverses: true)`
        var reversedTransforms: [AnimationTransform] = []
        var current = syntax

        while case .call(let call) = current,
              case .member(let base?, let methodName) = call.callee,
              !Self.isValidAnimationBase(base) {
            switch methodName {
            case "delay":
                guard call.arguments.count == 1,
                      let arg0 = call.unlabeledArgument(at: 0),
                      let delay = Self.parseNonNegativeFinite(arg0.expression) else {
                    return nil
                }
                reversedTransforms.append(.delay(delay))
                current = base

            case "speed":
                guard call.arguments.count == 1,
                      let arg0 = call.unlabeledArgument(at: 0),
                      let speed = Self.parsePositiveFinite(arg0.expression) else {
                    return nil
                }
                reversedTransforms.append(.speed(speed))
                current = base

            case "repeatForever":
                var autoreverses = true
                for arg in call.arguments {
                    guard arg.label == "autoreverses",
                          let parsed = Bool(syntax: arg.expression) else {
                        return nil
                    }
                    autoreverses = parsed
                }
                guard call.arguments.count <= 1 else { return nil }
                reversedTransforms.append(.repeatForever(autoreverses: autoreverses))
                current = base

            case "repeatCount":
                guard let countArg = call.unlabeledArgument(at: 0),
                      let count = Int(syntax: countArg.expression),
                      count > 0, count <= 1_000 else {
                    return nil
                }
                var autoreverses = true
                if call.arguments.count == 2 {
                    guard let revArg = call.argument(named: "autoreverses"),
                          let parsed = Bool(syntax: revArg.expression) else {
                        return nil
                    }
                    autoreverses = parsed
                } else if call.arguments.count != 1 {
                    return nil
                }
                reversedTransforms.append(.repeatCount(count, autoreverses: autoreverses))
                current = base

            default:
                return nil
            }
        }

        guard var baseAnimation = Self.parseBaseAnimation(current) else {
            return nil
        }

        for transform in reversedTransforms.reversed() {
            switch transform {
            case .delay(let delay):
                baseAnimation = baseAnimation.delay(delay)
            case .speed(let speed):
                baseAnimation = baseAnimation.speed(speed)
            case .repeatCount(let count, let autoreverses):
                baseAnimation = baseAnimation.repeatCount(count, autoreverses: autoreverses)
            case .repeatForever(let autoreverses):
                baseAnimation = baseAnimation.repeatForever(autoreverses: autoreverses)
            }
        }

        self = baseAnimation
    }

    private static func parseBaseAnimation(_ syntax: ModifierExpr) -> Animation? {
        // Handle simple member access like .default, .easeIn, Animation.spring
        if case .member(let base, let name) = syntax,
           Self.isValidAnimationBase(base) {
            switch name {
            case "default": return .default
            case "easeIn": return .easeIn
            case "easeOut": return .easeOut
            case "easeInOut": return .easeInOut
            case "linear": return .linear
            case "spring": return .spring
            case "bouncy": return .bouncy
            case "smooth": return .smooth
            case "snappy": return .snappy
            case "interactiveSpring": return .interactiveSpring
            case "interpolatingSpring": return .interpolatingSpring
            default: return nil
            }
        }

        // Handle function calls like .easeIn(duration: 0.5), .spring(bounce: 0.3),
        // .interpolatingSpring(stiffness: 170, damping: 12), .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)
        if case .call(let functionCall) = syntax,
           case .member(let base, let methodName) = functionCall.callee,
           Self.isValidAnimationBase(base) {

            switch methodName {
            case "easeIn", "easeOut", "easeInOut", "linear":
                let duration: Double?
                if let durationArg = functionCall.argument(named: "duration") {
                    guard functionCall.arguments.count == 1,
                          let parsed = Self.parseNonNegativeFinite(durationArg.expression) else {
                        return nil
                    }
                    duration = parsed
                } else {
                    guard functionCall.arguments.isEmpty else { return nil }
                    duration = nil
                }

                switch methodName {
                case "easeIn":
                    return duration.map { .easeIn(duration: $0) } ?? .easeIn
                case "easeOut":
                    return duration.map { .easeOut(duration: $0) } ?? .easeOut
                case "easeInOut":
                    return duration.map { .easeInOut(duration: $0) } ?? .easeInOut
                case "linear":
                    return duration.map { .linear(duration: $0) } ?? .linear
                default:
                    return nil
                }

            case "spring":
                var duration: Double?
                var bounce: Double?
                var blendDuration: Double?
                for arg in functionCall.arguments {
                    switch arg.label {
                    case "duration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        duration = v
                    case "bounce":
                        guard let v = Self.parseFinite(arg.expression) else { return nil }
                        bounce = v
                    case "blendDuration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        blendDuration = v
                    default:
                        return nil
                    }
                }
                if duration == nil && bounce == nil && blendDuration == nil {
                    return .spring
                }
                return .spring(
                    duration: duration ?? 0.5,
                    bounce: bounce ?? 0.0,
                    blendDuration: blendDuration ?? 0.0
                )

            case "bouncy", "smooth", "snappy":
                var duration: Double?
                var extraBounce: Double?
                for arg in functionCall.arguments {
                    switch arg.label {
                    case "duration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        duration = v
                    case "extraBounce":
                        guard let v = Self.parseFinite(arg.expression) else { return nil }
                        extraBounce = v
                    default:
                        return nil
                    }
                }
                switch methodName {
                case "bouncy":
                    return (duration == nil && extraBounce == nil)
                        ? .bouncy
                        : .bouncy(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                case "smooth":
                    return (duration == nil && extraBounce == nil)
                        ? .smooth
                        : .smooth(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                case "snappy":
                    return (duration == nil && extraBounce == nil)
                        ? .snappy
                        : .snappy(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                default:
                    return nil
                }

            case "interactiveSpring":
                var duration: Double?
                var extraBounce: Double?
                var blendDuration: Double?
                for arg in functionCall.arguments {
                    switch arg.label {
                    case "duration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        duration = v
                    case "extraBounce":
                        guard let v = Self.parseFinite(arg.expression) else { return nil }
                        extraBounce = v
                    case "blendDuration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        blendDuration = v
                    default:
                        return nil
                    }
                }
                if duration == nil && extraBounce == nil && blendDuration == nil {
                    return .interactiveSpring
                }
                return .interactiveSpring(
                    duration: duration ?? 0.15,
                    extraBounce: extraBounce ?? 0.0,
                    blendDuration: blendDuration ?? 0.0
                )

            case "interpolatingSpring":
                var mass: Double?
                var stiffness: Double?
                var damping: Double?
                var duration: Double?
                var bounce: Double?
                var initialVelocity: Double?
                for arg in functionCall.arguments {
                    switch arg.label {
                    case "mass":
                        guard let v = Self.parsePositiveFinite(arg.expression) else { return nil }
                        mass = v
                    case "stiffness":
                        guard let v = Self.parsePositiveFinite(arg.expression) else { return nil }
                        stiffness = v
                    case "damping":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        damping = v
                    case "duration":
                        guard let v = Self.parseNonNegativeFinite(arg.expression) else { return nil }
                        duration = v
                    case "bounce":
                        guard let v = Self.parseFinite(arg.expression) else { return nil }
                        bounce = v
                    case "initialVelocity":
                        guard let v = Self.parseFinite(arg.expression) else { return nil }
                        initialVelocity = v
                    default:
                        return nil
                    }
                }
                if stiffness != nil || damping != nil || mass != nil {
                    guard duration == nil && bounce == nil else { return nil }
                    return .interpolatingSpring(
                        mass: mass ?? 1.0,
                        stiffness: stiffness ?? 170.0,
                        damping: damping ?? 15.0,
                        initialVelocity: initialVelocity ?? 0.0
                    )
                }
                if duration != nil || bounce != nil || initialVelocity != nil {
                    return .interpolatingSpring(
                        duration: duration ?? 0.5,
                        bounce: bounce ?? 0.0,
                        initialVelocity: initialVelocity ?? 0.0
                    )
                }
                return .interpolatingSpring

            case "timingCurve":
                // .timingCurve(c0x, c0y, c1x, c1y, duration: d)
                guard functionCall.arguments.count == 4 || functionCall.arguments.count == 5,
                      let c0x = functionCall.unlabeledArgument(at: 0).flatMap({ Self.parseFinite($0.expression) }),
                      let c0y = functionCall.unlabeledArgument(at: 1).flatMap({ Self.parseFinite($0.expression) }),
                      let c1x = functionCall.unlabeledArgument(at: 2).flatMap({ Self.parseFinite($0.expression) }),
                      let c1y = functionCall.unlabeledArgument(at: 3).flatMap({ Self.parseFinite($0.expression) }) else {
                    return nil
                }
                let duration: Double
                if functionCall.arguments.count == 5 {
                    guard let durArg = functionCall.argument(named: "duration"),
                          let parsed = Self.parseNonNegativeFinite(durArg.expression) else {
                        return nil
                    }
                    duration = parsed
                } else {
                    duration = 0.35
                }
                return .timingCurve(c0x, c0y, c1x, c1y, duration: duration)

            default:
                return nil
            }
        }

        return nil
    }
}

import SwiftUI
import SwiftSyntax

extension Animation: SyntaxConvertible {
    private static func isValidAnimationBase(_ base: ExprSyntax?) -> Bool {
        guard let base else { return true }
        return base.as(DeclReferenceExprSyntax.self)?.baseName.text == "Animation"
    }

    private static func parseNonNegativeFinite(_ expr: ExprSyntax) -> Double? {
        guard let value = Double(syntax: expr), value.isFinite, value >= 0 else {
            return nil
        }
        return value
    }

    private static func parseFinite(_ expr: ExprSyntax) -> Double? {
        guard let value = Double(syntax: expr), value.isFinite else {
            return nil
        }
        return value
    }

    public init?(syntax: some SyntaxProtocol) {
        // Handle simple member access like .default, .easeIn, Animation.spring
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           Self.isValidAnimationBase(memberAccess.base) {
            switch memberAccess.declName.baseName.text {
            case "default": self = .default
            case "easeIn": self = .easeIn
            case "easeOut": self = .easeOut
            case "easeInOut": self = .easeInOut
            case "linear": self = .linear
            case "spring": self = .spring
            case "bouncy": self = .bouncy
            case "smooth": self = .smooth
            case "snappy": self = .snappy
            case "interactiveSpring": self = .interactiveSpring
            default: return nil
            }
            return
        }

        // Handle function calls like .easeIn(duration: 0.5), .spring(bounce: 0.3), .bouncy(extraBounce: 0.2)
        if let functionCall = syntax.as(FunctionCallExprSyntax.self),
           let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self),
           Self.isValidAnimationBase(memberAccess.base) {
            let methodName = memberAccess.declName.baseName.text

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
                    self = duration.map { .easeIn(duration: $0) } ?? .easeIn
                case "easeOut":
                    self = duration.map { .easeOut(duration: $0) } ?? .easeOut
                case "easeInOut":
                    self = duration.map { .easeInOut(duration: $0) } ?? .easeInOut
                case "linear":
                    self = duration.map { .linear(duration: $0) } ?? .linear
                default:
                    return nil
                }
                return

            case "spring":
                var duration: Double?
                var bounce: Double?
                var blendDuration: Double?
                for arg in functionCall.arguments {
                    switch arg.label?.text {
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
                    self = .spring
                } else {
                    self = .spring(
                        duration: duration ?? 0.5,
                        bounce: bounce ?? 0.0,
                        blendDuration: blendDuration ?? 0.0
                    )
                }
                return

            case "bouncy", "smooth", "snappy":
                var duration: Double?
                var extraBounce: Double?
                for arg in functionCall.arguments {
                    switch arg.label?.text {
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
                    if duration == nil && extraBounce == nil {
                        self = .bouncy
                    } else {
                        self = .bouncy(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                    }
                case "smooth":
                    if duration == nil && extraBounce == nil {
                        self = .smooth
                    } else {
                        self = .smooth(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                    }
                case "snappy":
                    if duration == nil && extraBounce == nil {
                        self = .snappy
                    } else {
                        self = .snappy(duration: duration ?? 0.5, extraBounce: extraBounce ?? 0.0)
                    }
                default:
                    return nil
                }
                return

            case "interactiveSpring":
                var duration: Double?
                var extraBounce: Double?
                var blendDuration: Double?
                for arg in functionCall.arguments {
                    switch arg.label?.text {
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
                    self = .interactiveSpring
                } else {
                    self = .interactiveSpring(
                        duration: duration ?? 0.15,
                        extraBounce: extraBounce ?? 0.0,
                        blendDuration: blendDuration ?? 0.0
                    )
                }
                return

            default:
                return nil
            }
        }

        return nil
    }
}

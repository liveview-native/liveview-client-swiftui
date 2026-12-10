import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 26.0, *)
extension SensoryFeedback: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access like .success, .warning, SensoryFeedback.impact, etc.
        if let name = syntax.memberName(allowingBase: "SensoryFeedback") {
            switch name {
            // Standard feedback types
            case "success": self = .success
            case "warning": self = .warning
            case "error": self = .error
            case "selection": self = .selection
            case "increase": self = .increase
            case "decrease": self = .decrease
            case "start": self = .start
            case "stop": self = .stop
            case "alignment": self = .alignment
            case "levelChange": self = .levelChange
            case "impact": self = .impact
            case "pathComplete": self = .pathComplete
            default: return nil
            }
            return
        }

        // Handle function calls like .impact(flexibility:intensity:) or .impact(weight:intensity:)
        if case .call(let functionCall) = syntax,
           functionCall.callee.memberName(allowingBase: "SensoryFeedback") == "impact" {
            if functionCall.arguments.isEmpty {
                self = .impact
                return
            }

            var flexibility: SensoryFeedback.Flexibility?
            var weight: SensoryFeedback.Weight?
            var intensity: Double?

            for arg in functionCall.arguments {
                switch arg.label {
                case "flexibility":
                    guard flexibility == nil,
                          let parsed = SensoryFeedback.Flexibility(syntax: arg.expression) else {
                        return nil
                    }
                    flexibility = parsed
                case "weight":
                    guard weight == nil,
                          let parsed = SensoryFeedback.Weight(syntax: arg.expression) else {
                        return nil
                    }
                    weight = parsed
                case "intensity":
                    guard intensity == nil,
                          let parsed = Double(finiteSyntax: arg.expression) else {
                        return nil
                    }
                    intensity = parsed
                default:
                    return nil
                }
            }

            if let flexibility {
                guard weight == nil else { return nil }
                self = .impact(flexibility: flexibility, intensity: intensity ?? 1.0)
                return
            }
            if let weight {
                self = .impact(weight: weight, intensity: intensity ?? 1.0)
                return
            }
            return nil
        }

        return nil
    }
}

// MARK: - SensoryFeedback.Flexibility

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 26.0, *)
extension SensoryFeedback.Flexibility: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["SensoryFeedback.Flexibility", "Flexibility"]) else {
            return nil
        }

        switch name {
        case "rigid": self = .rigid
        case "solid": self = .solid
        case "soft": self = .soft
        default: return nil
        }
    }
}

// MARK: - SensoryFeedback.Weight

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 26.0, *)
extension SensoryFeedback.Weight: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["SensoryFeedback.Weight", "Weight"]) else {
            return nil
        }

        switch name {
        case "light": self = .light
        case "medium": self = .medium
        case "heavy": self = .heavy
        default: return nil
        }
    }
}

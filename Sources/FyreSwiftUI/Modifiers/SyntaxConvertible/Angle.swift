import SwiftUI

extension Angle: SyntaxConvertible {
    private static func parseAngleValue(_ expr: ModifierExpr) -> Double? {
        if let value = Double(syntax: expr), value.isFinite {
            return value
        }
        // Support .pi, Double.pi, CGFloat.pi, -.pi, +.pi
        if case .member(let base, "pi") = expr {
            let baseName = base?.identifierName
            if base == nil || baseName == "Double" || baseName == "CGFloat" {
                return .pi
            }
        }
        if case .prefix(let op, let operand) = expr,
           (op == "-" || op == "+"),
           case .member(let base, "pi") = operand {
            let baseName = base?.identifierName
            if base == nil || baseName == "Double" || baseName == "CGFloat" {
                return op == "-" ? -.pi : .pi
            }
        }
        return nil
    }

    public init?(syntax: ModifierExpr) {
        // Handle VML/CSS degree literals (e.g., `45deg`, `12.5deg`, `-90deg`, `+45deg`).
        if case .angleDegrees(let degrees, _) = syntax, degrees.isFinite {
            self = .degrees(degrees)
            return
        }
        if case .prefix(let op, .angleDegrees(let degrees, _)) = syntax,
           (op == "-" || op == "+"),
           degrees.isFinite {
            self = .degrees(op == "-" ? -degrees : degrees)
            return
        }

        // Handle .zero / Angle.zero
        if case .member(let base, let name) = syntax {
            guard base == nil || base?.identifierName == "Angle" else { return nil }
            switch name {
            case "zero":
                self = .zero
                return
            default:
                return nil
            }
        }

        guard case .call(let functionCall) = syntax else {
            return nil
        }

        // Handle .degrees(...), Angle.degrees(...), .radians(...), Angle.radians(...), .init(degrees:/radians:)
        if case .member(let base, let methodName) = functionCall.callee {
            guard base == nil || base?.identifierName == "Angle" else { return nil }

            switch methodName {
            case "degrees":
                guard functionCall.arguments.count == 1,
                      let firstArg = functionCall.unlabeledArgument(at: 0),
                      let value = Self.parseAngleValue(firstArg.expression) else {
                    return nil
                }
                self = .degrees(value)
                return
            case "radians":
                guard functionCall.arguments.count == 1,
                      let firstArg = functionCall.unlabeledArgument(at: 0),
                      let value = Self.parseAngleValue(firstArg.expression) else {
                    return nil
                }
                self = .radians(value)
                return
            case "init":
                guard let parsed = Self.parseConstructor(functionCall) else { return nil }
                self = parsed
                return
            default:
                return nil
            }
        }

        // Handle Angle(degrees: 90) or Angle(radians: .pi)
        if case .identifier("Angle") = functionCall.callee {
            guard let parsed = Self.parseConstructor(functionCall) else { return nil }
            self = parsed
            return
        }

        return nil
    }

    private static func parseConstructor(_ functionCall: ModifierCall) -> Angle? {
        guard functionCall.arguments.count == 1 else { return nil }
        if let degreesArg = functionCall.argument(named: "degrees"),
           let value = Self.parseAngleValue(degreesArg.expression) {
            return .init(degrees: value)
        }
        if let radiansArg = functionCall.argument(named: "radians"),
           let value = Self.parseAngleValue(radiansArg.expression) {
            return .init(radians: value)
        }
        return nil
    }
}

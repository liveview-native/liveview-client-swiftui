import SwiftUI
import SwiftSyntax

extension Angle: SyntaxConvertible {
    private static func parseAngleValue(_ expr: ExprSyntax) -> Double? {
        if let value = Double(syntax: expr), value.isFinite {
            return value
        }
        // Support .pi, Double.pi, CGFloat.pi, -.pi, +.pi
        if let memberAccess = expr.as(MemberAccessExprSyntax.self),
           memberAccess.declName.baseName.text == "pi" {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            if base == nil || base == "Double" || base == "CGFloat" {
                return .pi
            }
        }
        if let prefixExpr = expr.as(PrefixOperatorExprSyntax.self),
           (prefixExpr.operator.text == "-" || prefixExpr.operator.text == "+"),
           let memberAccess = prefixExpr.expression.as(MemberAccessExprSyntax.self),
           memberAccess.declName.baseName.text == "pi" {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            if base == nil || base == "Double" || base == "CGFloat" {
                return prefixExpr.operator.text == "-" ? -.pi : .pi
            }
        }
        return nil
    }

    public init?(syntax: some SyntaxProtocol) {
        // Handle .zero / Angle.zero
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            guard base == nil || base == "Angle" else { return nil }
            switch memberAccess.declName.baseName.text {
            case "zero":
                self = .zero
                return
            default:
                return nil
            }
        }

        guard let functionCall = syntax.as(FunctionCallExprSyntax.self) else {
            return nil
        }

        // Handle .degrees(...), Angle.degrees(...), .radians(...), Angle.radians(...), .init(degrees:/radians:)
        if let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            guard base == nil || base == "Angle" else { return nil }

            let methodName = memberAccess.declName.baseName.text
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
        if let declRef = functionCall.calledExpression.as(DeclReferenceExprSyntax.self),
           declRef.baseName.text == "Angle" {
            guard let parsed = Self.parseConstructor(functionCall) else { return nil }
            self = parsed
            return
        }

        return nil
    }

    private static func parseConstructor(_ functionCall: FunctionCallExprSyntax) -> Angle? {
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

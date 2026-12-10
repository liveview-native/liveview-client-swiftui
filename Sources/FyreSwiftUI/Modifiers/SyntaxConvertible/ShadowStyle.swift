import SwiftUI

extension ShadowStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function calls like .drop(radius: 5) or .inner(radius: 5)
        guard case .call(let functionCall) = syntax,
              case .member(let baseExpr, let name) = functionCall.callee else {
            return nil
        }

        guard baseExpr == nil || baseExpr?.identifierName == "ShadowStyle" else {
            return nil
        }

        guard name == "drop" || name == "inner" else {
            return nil
        }

        var color: Color = .init(.sRGBLinear, white: 0, opacity: 0.33)
        var radius: CGFloat?
        var x: CGFloat = 0
        var y: CGFloat = 0

        for arg in functionCall.arguments {
            switch arg.label {
            case "color":
                guard let parsed = Color(syntax: arg.expression) else { return nil }
                color = parsed
            case "radius":
                guard let parsed = CGFloat(syntax: arg.expression),
                      parsed.isFinite, parsed >= 0 else { return nil }
                radius = parsed
            case "x":
                guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite else { return nil }
                x = parsed
            case "y":
                guard let parsed = CGFloat(syntax: arg.expression), parsed.isFinite else { return nil }
                y = parsed
            default:
                return nil
            }
        }

        guard let resolvedRadius = radius else { return nil }

        switch name {
        case "drop":
            self = .drop(color: color, radius: resolvedRadius, x: x, y: y)
        case "inner":
            self = .inner(color: color, radius: resolvedRadius, x: x, y: y)
        default:
            return nil
        }
    }
}

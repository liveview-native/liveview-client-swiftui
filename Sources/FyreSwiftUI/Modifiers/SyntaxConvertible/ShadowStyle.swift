import SwiftUI
import SwiftSyntax

extension ShadowStyle: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle function calls like .drop(radius: 5) or .inner(radius: 5)
        guard let functionCall = syntax.as(FunctionCallExprSyntax.self),
              let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self) else {
            return nil
        }

        let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
        guard base == nil || base == "ShadowStyle" else {
            return nil
        }

        let name = memberAccess.declName.baseName.text
        guard name == "drop" || name == "inner" else {
            return nil
        }

        var color: Color = .init(.sRGBLinear, white: 0, opacity: 0.33)
        var radius: CGFloat?
        var x: CGFloat = 0
        var y: CGFloat = 0

        for arg in functionCall.arguments {
            switch arg.label?.text {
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

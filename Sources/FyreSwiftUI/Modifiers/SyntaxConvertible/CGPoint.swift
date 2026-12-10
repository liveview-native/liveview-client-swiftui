import SwiftUI

extension CGPoint: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle .zero / CGPoint.zero
        if syntax.memberName(allowingBase: "CGPoint") == "zero" {
            self = .zero
            return
        }

        // Handle CGPoint() or CGPoint(x: 10, y: 20) / .init(x: 10, y: 20)
        guard case .call(let call) = syntax,
              call.isInitializerCall(for: "CGPoint") else {
            return nil
        }

        if call.arguments.isEmpty {
            self = .zero
            return
        }

        guard call.arguments.count == 2 else {
            return nil
        }

        var x: CGFloat?
        var y: CGFloat?

        for arg in call.arguments {
            switch arg.label {
            case "x":
                guard x == nil, let val = CGFloat(finiteSyntax: arg.expression) else {
                    return nil
                }
                x = val
            case "y":
                guard y == nil, let val = CGFloat(finiteSyntax: arg.expression) else {
                    return nil
                }
                y = val
            default:
                return nil
            }
        }

        guard let resolvedX = x, let resolvedY = y else {
            return nil
        }
        self = CGPoint(x: resolvedX, y: resolvedY)
    }
}

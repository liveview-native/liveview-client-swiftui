import SwiftUI

extension CGPoint: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle CGPoint(x: 10, y: 20) style
        if case .call(let call) = syntax {
            var x: CGFloat = 0
            var y: CGFloat = 0

            for arg in call.arguments {
                if arg.label == "x", let val = CGFloat(syntax: arg.expression) {
                    x = val
                } else if arg.label == "y", let val = CGFloat(syntax: arg.expression) {
                    y = val
                }
            }
            self = CGPoint(x: x, y: y)
            return
        }
        return nil
    }
}

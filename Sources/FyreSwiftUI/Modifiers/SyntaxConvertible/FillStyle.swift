import SwiftUI

extension FillStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function call expressions: FillStyle(eoFill: true, antialiased: false)
        guard case .call(let call) = syntax,
              case .identifier("FillStyle") = call.callee else {
            return nil
        }

        // Default values
        var eoFill: Bool = false
        var antialiased: Bool = true

        for arg in call.arguments {
            switch arg.label {
            case "eoFill":
                if let boolValue = Bool(syntax: arg.expression) {
                    eoFill = boolValue
                }
            case "antialiased":
                if let boolValue = Bool(syntax: arg.expression) {
                    antialiased = boolValue
                }
            default:
                break
            }
        }

        self.init(eoFill: eoFill, antialiased: antialiased)
    }
}

import SwiftUI

extension ListItemTint: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function calls like .fixed(.red) or ListItemTint.preferred(.blue)
        if case .call(let call) = syntax,
           let name = call.callee.memberName(allowingBase: "ListItemTint"),
           call.arguments.count == 1,
           let colorArg = call.unlabeledArgument(at: 0),
           let color = Color(syntax: colorArg.expression) {
            switch name {
            case "fixed":
                self = .fixed(color)
                return
            case "preferred":
                self = .preferred(color)
                return
            default:
                return nil
            }
        }

        // Handle static properties like .monochrome / ListItemTint.monochrome
        if syntax.memberName(allowingBase: "ListItemTint") == "monochrome" {
            self = .monochrome
            return
        }

        return nil
    }
}

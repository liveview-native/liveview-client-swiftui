import SwiftUI

extension ListItemTint: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function calls like .fixed(.red) or .preferred(.blue)
        if case .call(let call) = syntax,
           case .member(_, let name) = call.callee,
           let colorArg = call.arguments.first,
           let color = Color(syntax: colorArg.expression) {
            switch name {
            case "fixed":
                self = .fixed(color)
                return
            case "preferred":
                self = .preferred(color)
                return
            default:
                break
            }
        }

        // Handle static properties like .monochrome
        if case .member(_, "monochrome") = syntax {
            self = .monochrome
            return
        }

        return nil
    }
}

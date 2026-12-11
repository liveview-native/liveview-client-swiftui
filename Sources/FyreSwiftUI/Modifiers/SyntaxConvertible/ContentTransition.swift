import SwiftUI

extension ContentTransition: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "ContentTransition") {
            switch name {
            case "identity": self = .identity
            case "opacity": self = .opacity
            case "interpolate": self = .interpolate
            case "symbolEffect": self = .symbolEffect
            case "numericText": self = .numericText()
            default: return nil
            }
            return
        }

        if case .call(let call) = syntax,
           let name = call.callee.memberName(allowingBase: "ContentTransition"),
           name == "numericText" {
            if call.arguments.isEmpty {
                self = .numericText()
                return
            }
            if call.arguments.count == 1,
               let countsDownArg = call.argument(named: "countsDown"),
               let countsDown = Bool(syntax: countsDownArg.expression) {
                self = .numericText(countsDown: countsDown)
                return
            }
            return nil
        }

        return nil
    }
}

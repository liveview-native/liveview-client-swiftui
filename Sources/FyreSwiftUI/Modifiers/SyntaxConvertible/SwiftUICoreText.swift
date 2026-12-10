import SwiftUI

extension SwiftUICore.Text: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // String literal: "Hello"
        if let literal = String(syntax: syntax) {
            self = SwiftUICore.Text(literal)
            return
        }

        // Text("Hello"), SwiftUI.Text("Hello"), SwiftUICore.Text("Hello"), Text(verbatim: "Hello")
        if case .call(let call) = syntax {
            let isTextCall: Bool
            switch call.callee {
            case .identifier("Text"):
                isTextCall = true
            case .member(let baseExpr, "Text"):
                let base = baseExpr?.identifierName
                isTextCall = base == "SwiftUI" || base == "SwiftUICore"
            default:
                isTextCall = false
            }

            guard isTextCall, call.arguments.count == 1 else {
                return nil
            }

            if let verbatimArg = call.argument(named: "verbatim"),
               let verbatim = String(syntax: verbatimArg.expression) {
                self = SwiftUICore.Text(verbatim: verbatim)
                return
            }

            if let firstArg = call.unlabeledArgument(at: 0),
               let value = String(syntax: firstArg.expression) {
                self = SwiftUICore.Text(value)
                return
            }
        }

        return nil
    }
}

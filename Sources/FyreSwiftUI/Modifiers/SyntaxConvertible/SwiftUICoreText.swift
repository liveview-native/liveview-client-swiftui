import SwiftUI
import SwiftSyntax

extension SwiftUICore.Text: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // String literal: "Hello"
        if let literal = String(syntax: syntax) {
            self = SwiftUICore.Text(literal)
            return
        }

        // Text("Hello"), SwiftUI.Text("Hello"), SwiftUICore.Text("Hello"), Text(verbatim: "Hello")
        if let call = syntax.as(FunctionCallExprSyntax.self) {
            let isTextCall: Bool
            if let declRef = call.calledExpression.as(DeclReferenceExprSyntax.self) {
                isTextCall = declRef.baseName.text == "Text"
            } else if let memberAccess = call.calledExpression.as(MemberAccessExprSyntax.self),
                      memberAccess.declName.baseName.text == "Text",
                      let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text {
                isTextCall = base == "SwiftUI" || base == "SwiftUICore"
            } else {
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

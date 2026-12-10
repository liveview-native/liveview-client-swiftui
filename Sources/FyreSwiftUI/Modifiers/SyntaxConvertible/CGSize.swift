import SwiftUI
import SwiftSyntax

extension CGSize: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        // Handle .zero / CGSize.zero
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.declName.baseName.text == "zero" {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            if base == nil || base == "CGSize" {
                self = .zero
                return
            }
            return nil
        }

        // Handle CGSize(width: 100, height: 200) or .init(width: 100, height: 200)
        guard let functionCall = syntax.as(FunctionCallExprSyntax.self) else { return nil }

        let isValidCall: Bool
        if let memberAccess = functionCall.calledExpression.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            isValidCall = memberAccess.declName.baseName.text == "init" && (base == nil || base == "CGSize")
        } else if let declRef = functionCall.calledExpression.as(DeclReferenceExprSyntax.self) {
            isValidCall = declRef.baseName.text == "CGSize"
        } else {
            isValidCall = false
        }

        guard isValidCall, functionCall.arguments.count == 2 else { return nil }

        guard let widthArg = functionCall.argument(named: "width"),
              let heightArg = functionCall.argument(named: "height"),
              let width = CGFloat(syntax: widthArg.expression),
              let height = CGFloat(syntax: heightArg.expression),
              width.isFinite, height.isFinite
        else { return nil }

        self = CGSize(width: width, height: height)
    }
}

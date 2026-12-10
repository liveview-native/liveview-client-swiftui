import SwiftUI
import SwiftSyntax

extension UnitPoint: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let expr = syntax.as(ExprSyntax.self) else { return nil }

        // Handle member access expressions like .center, UnitPoint.topLeading, etc.
        if let memberAccess = expr.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            guard base == nil || base == "UnitPoint" else { return nil }

            switch memberAccess.declName.baseName.text {
            case "zero": self = .zero
            case "center": self = .center
            case "leading": self = .leading
            case "trailing": self = .trailing
            case "top": self = .top
            case "bottom": self = .bottom
            case "topLeading": self = .topLeading
            case "topTrailing": self = .topTrailing
            case "bottomLeading": self = .bottomLeading
            case "bottomTrailing": self = .bottomTrailing
            default: return nil
            }
            return
        }

        // Handle UnitPoint(x: 0.5, y: 0.5) or .init(x: 0.5, y: 0.5)
        if let funcCall = expr.as(FunctionCallExprSyntax.self) {
            let isValidCall: Bool
            if let calledExpr = funcCall.calledExpression.as(DeclReferenceExprSyntax.self) {
                isValidCall = calledExpr.baseName.text == "UnitPoint"
            } else if let memberAccess = funcCall.calledExpression.as(MemberAccessExprSyntax.self) {
                let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
                isValidCall = memberAccess.declName.baseName.text == "init" && (base == nil || base == "UnitPoint")
            } else {
                isValidCall = false
            }

            guard isValidCall,
                  funcCall.arguments.count == 2,
                  let x = funcCall.argument(named: "x").flatMap({ CGFloat(syntax: $0.expression) }),
                  let y = funcCall.argument(named: "y").flatMap({ CGFloat(syntax: $0.expression) }),
                  x.isFinite, y.isFinite else {
                return nil
            }
            self = UnitPoint(x: x, y: y)
            return
        }

        return nil
    }
}

//
//  EdgeInsets.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

extension EdgeInsets: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let call = syntax.as(FunctionCallExprSyntax.self) else { return nil }

        let isValidCall: Bool
        if let declRef = call.calledExpression.as(DeclReferenceExprSyntax.self) {
            isValidCall = declRef.baseName.text == "EdgeInsets"
        } else if let memberAccess = call.calledExpression.as(MemberAccessExprSyntax.self) {
            let base = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text
            isValidCall = memberAccess.declName.baseName.text == "init" && (base == nil || base == "EdgeInsets")
        } else {
            isValidCall = false
        }

        guard isValidCall else { return nil }

        guard let top = call.argument(named: "top").flatMap({ CGFloat(syntax: $0.expression) }),
              let leading = call.argument(named: "leading").flatMap({ CGFloat(syntax: $0.expression) }),
              let bottom = call.argument(named: "bottom").flatMap({ CGFloat(syntax: $0.expression) }),
              let trailing = call.argument(named: "trailing").flatMap({ CGFloat(syntax: $0.expression) }),
              top.isFinite, leading.isFinite, bottom.isFinite, trailing.isFinite
        else { return nil }

        self.init(
            top: top,
            leading: leading,
            bottom: bottom,
            trailing: trailing
        )
    }
}

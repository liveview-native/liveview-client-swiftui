//
//  EdgeInsets.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

extension EdgeInsets: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let call = syntax.as(FunctionCallExprSyntax.self),
              let top = call.argument(named: "top").flatMap({ CGFloat(syntax: $0.expression) }),
              let leading = call.argument(named: "leading").flatMap({ CGFloat(syntax: $0.expression) }),
              let bottom = call.argument(named: "bottom").flatMap({ CGFloat(syntax: $0.expression) }),
              let trailing = call.argument(named: "trailing").flatMap({ CGFloat(syntax: $0.expression) })
        else { return nil }
        self.init(
            top: top,
            leading: leading,
            bottom: bottom,
            trailing: trailing
        )
    }
}

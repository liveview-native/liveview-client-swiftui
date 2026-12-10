//
//  EdgeInsets.swift
//  FyreSwiftUI
//

import SwiftUI

extension EdgeInsets: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .call(let call) = syntax else { return nil }

        let isValidCall: Bool
        switch call.callee {
        case .identifier(let name):
            isValidCall = name == "EdgeInsets"
        case .member(let base, let name):
            isValidCall = name == "init" && (base == nil || base?.identifierName == "EdgeInsets")
        default:
            isValidCall = false
        }

        guard isValidCall else { return nil }

        guard let top: CGFloat = call.argument(named: "top"),
              let leading: CGFloat = call.argument(named: "leading"),
              let bottom: CGFloat = call.argument(named: "bottom"),
              let trailing: CGFloat = call.argument(named: "trailing"),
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

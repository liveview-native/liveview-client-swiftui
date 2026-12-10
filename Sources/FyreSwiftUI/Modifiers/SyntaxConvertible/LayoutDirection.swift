import SwiftUI

extension LayoutDirection: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "LayoutDirection") else {
            return nil
        }

        switch name {
        case "leftToRight":
            self = .leftToRight
        case "rightToLeft":
            self = .rightToLeft
        default:
            return nil
        }
    }
}

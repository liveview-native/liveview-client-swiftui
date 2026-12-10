import SwiftUI

extension LayoutDirectionBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "LayoutDirectionBehavior") else {
            return nil
        }

        switch name {
        case "fixed":
            self = .fixed
        case "mirrors":
            self = .mirrors
        default:
            return nil
        }
    }
}

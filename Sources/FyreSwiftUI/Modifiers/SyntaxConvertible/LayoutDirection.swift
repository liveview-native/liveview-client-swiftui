import SwiftUI

extension LayoutDirection: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

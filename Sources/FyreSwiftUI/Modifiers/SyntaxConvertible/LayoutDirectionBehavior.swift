import SwiftUI

extension LayoutDirectionBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

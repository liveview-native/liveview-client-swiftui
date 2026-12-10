import SwiftUI

extension Text.Case: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "uppercase":
            self = .uppercase
        case "lowercase":
            self = .lowercase
        default:
            return nil
        }
    }
}

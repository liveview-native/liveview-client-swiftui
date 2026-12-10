import SwiftUI

extension Text.Scale: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "default":
            self = .default
        case "secondary":
            self = .secondary
        default:
            return nil
        }
    }
}

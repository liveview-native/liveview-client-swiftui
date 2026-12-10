import SwiftUI

extension ColorRenderingMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "nonLinear": self = .nonLinear
        case "linear": self = .linear
        case "extendedLinear": self = .extendedLinear
        default: return nil
        }
    }
}

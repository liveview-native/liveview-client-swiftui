import SwiftUI

extension SymbolVariants: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "none": self = .none
        case "circle": self = .circle
        case "square": self = .square
        case "rectangle": self = .rectangle
        case "fill": self = .fill
        case "slash": self = .slash
        default: return nil
        }
    }
}

import SwiftUI

extension Axis: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax
        else { return nil }

        switch name {
        case "horizontal":
            self = .horizontal
        case "vertical":
            self = .vertical
        default:
            return nil
        }
    }
}

extension Axis.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax
        else { return nil }

        switch name {
        case "horizontal":
            self = .horizontal
        case "vertical":
            self = .vertical
        default:
            return nil
        }
    }
}

import SwiftUI

extension Text.LineStyle.Pattern: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "dash":
            self = .dash
        case "dashDot":
            self = .dashDot
        case "dashDotDot":
            self = .dashDotDot
        case "dot":
            self = .dot
        case "solid":
            self = .solid
        default:
            return nil
        }
    }
}

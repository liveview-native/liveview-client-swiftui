import SwiftUI

extension VerticalEdge: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "bottom":
            self = .bottom
        case "top":
            self = .top
        default:
            return nil
        }
    }
}

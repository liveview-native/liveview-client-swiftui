import SwiftUI

extension VerticalAlignment: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "top":
            self = .top
        case "center":
            self = .center
        case "bottom":
            self = .bottom
        case "firstTextBaseline":
            self = .firstTextBaseline
        case "lastTextBaseline":
            self = .lastTextBaseline
        default:
            return nil
        }
    }
}

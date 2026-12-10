import SwiftUI

extension TextAlignment: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "leading":
            self = .leading
        case "center":
            self = .center
        case "trailing":
            self = .trailing
        default:
            return nil
        }
    }
}

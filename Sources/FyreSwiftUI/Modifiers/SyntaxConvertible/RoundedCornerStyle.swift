import SwiftUI

extension RoundedCornerStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "circular":
            self = .circular
        case "continuous":
            self = .continuous
        default:
            return nil
        }
    }
}

import SwiftUI

extension Prominence: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "standard": self = .standard
        case "increased": self = .increased
        default: return nil
        }
    }
}

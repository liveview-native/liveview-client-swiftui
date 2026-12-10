import SwiftUI

extension TextSelectionAffinity: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "upstream": self = .upstream
        case "downstream": self = .downstream
        default: return nil
        }
    }
}

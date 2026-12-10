import SwiftUI

extension ContentTransition: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "identity": self = .identity
        case "opacity": self = .opacity
        case "interpolate": self = .interpolate
        case "symbolEffect": self = .symbolEffect
        default: return nil
        }
    }
}

import SwiftUI

extension AnyTransition: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "identity": self = .identity
        case "opacity": self = .opacity
        case "slide": self = .slide
        case "scale": self = .scale
        default: return nil
        }
    }
}

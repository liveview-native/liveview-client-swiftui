import SwiftUI

extension AnyTransition: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AnyTransition") else {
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

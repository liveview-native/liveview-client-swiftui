import SwiftUI

extension ContentTransition: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ContentTransition") else {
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

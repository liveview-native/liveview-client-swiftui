import SwiftUI

#if os(macOS)
extension WindowToolbarFullScreenVisibility: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "WindowToolbarFullScreenVisibility") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "onHover": self = .onHover
        case "visible": self = .visible
        default: return nil
        }
    }
}
#endif

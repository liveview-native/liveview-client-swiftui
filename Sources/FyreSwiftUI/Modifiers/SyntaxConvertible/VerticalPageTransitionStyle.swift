import SwiftUI

#if os(watchOS)
extension VerticalPageTabViewStyle.TransitionStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["VerticalPageTabViewStyle.TransitionStyle", "TransitionStyle"]) else {
            return nil
        }

        switch name {
        case "identity":
            self = .identity
        case "automatic":
            self = .automatic
        default:
            return nil
        }
    }
}
#endif

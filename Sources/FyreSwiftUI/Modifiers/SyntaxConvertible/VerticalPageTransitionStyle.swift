import SwiftUI

#if os(watchOS)
extension VerticalPageTabViewStyle.TransitionStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

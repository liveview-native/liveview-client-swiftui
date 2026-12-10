#if os(iOS) || os(macOS)
import SwiftUI

@available(iOS 26.0, macOS 26.0, *)
extension TabSearchActivation: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "TabSearchActivation") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        default: return nil
        }
    }
}
#endif

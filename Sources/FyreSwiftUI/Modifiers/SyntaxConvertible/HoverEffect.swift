import SwiftUI

#if os(iOS) || os(tvOS) || os(visionOS)
@available(iOS 13.4, tvOS 16.0, *)
extension HoverEffect: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "HoverEffect") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "highlight": self = .highlight
        case "lift": self = .lift
        default: return nil
        }
    }
}
#endif

import SwiftUI

#if !os(watchOS)
extension Image.DynamicRange: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Image.DynamicRange") else {
            return nil
        }

        switch name {
        case "standard": self = .standard
        case "constrainedHigh": self = .constrainedHigh
        case "high": self = .high
        default: return nil
        }
    }
}
#endif

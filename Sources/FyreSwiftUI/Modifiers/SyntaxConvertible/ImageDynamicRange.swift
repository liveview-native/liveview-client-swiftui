import SwiftUI

#if !os(watchOS)
extension Image.DynamicRange: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

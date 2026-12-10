import SwiftUI

#if !os(tvOS) && !os(watchOS)
extension PaletteSelectionEffect: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "symbolVariant": self = .symbolVariant(.none)
        case "custom": return nil // Can't parse closure
        default: return nil
        }
    }
}
#endif

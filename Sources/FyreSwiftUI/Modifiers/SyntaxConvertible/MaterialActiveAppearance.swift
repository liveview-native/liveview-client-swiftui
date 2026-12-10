import SwiftUI

extension MaterialActiveAppearance: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        #if os(macOS)
        case "inactive": self = .inactive
        #endif
        case "active": self = .active
        default: return nil
        }
    }
}

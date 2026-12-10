#if os(macOS)
import SwiftUI

extension WindowInteractionBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "enabled": self = .enabled
        case "disabled": self = .disabled
        default: return nil
        }
    }
}
#endif

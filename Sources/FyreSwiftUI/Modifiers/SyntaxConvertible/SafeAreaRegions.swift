import SwiftUI

extension SafeAreaRegions: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "all": self = .all
        case "container": self = .container
        case "keyboard": self = .keyboard
        default: return nil
        }
    }
}

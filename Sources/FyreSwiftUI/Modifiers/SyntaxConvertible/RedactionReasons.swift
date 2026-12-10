import SwiftUI

extension RedactionReasons: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "placeholder": self = .placeholder
        case "privacy": self = .privacy
        case "invalidated": if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            self = .invalidated
        } else {
            return nil
        }
        default: return nil
        }
    }
}

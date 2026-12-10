import SwiftUI

#if !os(watchOS) && !os(tvOS)
extension BadgeProminence: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "standard": self = .standard
        case "decreased": self = .decreased
        case "increased": self = .increased
        default: return nil
        }
    }
}
#endif

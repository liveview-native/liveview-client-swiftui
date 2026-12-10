import SwiftUI

#if !os(watchOS) && !os(tvOS)
extension BadgeProminence: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "BadgeProminence") else {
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

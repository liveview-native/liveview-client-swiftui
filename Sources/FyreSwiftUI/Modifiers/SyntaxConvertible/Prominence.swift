import SwiftUI

extension Prominence: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Prominence") else {
            return nil
        }

        switch name {
        case "standard": self = .standard
        case "increased": self = .increased
        default: return nil
        }
    }
}

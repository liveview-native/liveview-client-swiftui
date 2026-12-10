import SwiftUI

extension DialogSeverity: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "DialogSeverity") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "standard": self = .standard
        case "critical": self = .critical
        default: return nil
        }
    }
}

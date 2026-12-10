import SwiftUI

extension DialogSeverity: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

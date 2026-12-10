import SwiftUI

extension MatchedGeometryProperties: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "frame": self = .frame
        case "position": self = .position
        case "size": self = .size
        default: return nil
        }
    }
}

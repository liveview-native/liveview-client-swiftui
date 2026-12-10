import SwiftUI

extension Text.TruncationMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "head": self = .head
        case "tail": self = .tail
        case "middle": self = .middle
        default: return nil
        }
    }
}

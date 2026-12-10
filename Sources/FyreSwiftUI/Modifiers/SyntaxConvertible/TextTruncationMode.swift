import SwiftUI

extension Text.TruncationMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Text.TruncationMode") else {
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

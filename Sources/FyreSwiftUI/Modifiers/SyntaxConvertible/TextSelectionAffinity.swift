import SwiftUI

extension TextSelectionAffinity: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "TextSelectionAffinity") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "upstream": self = .upstream
        case "downstream": self = .downstream
        default: return nil
        }
    }
}

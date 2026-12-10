import SwiftUI

extension Text.Case: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Text.Case") else {
            return nil
        }

        switch name {
        case "uppercase":
            self = .uppercase
        case "lowercase":
            self = .lowercase
        default:
            return nil
        }
    }
}

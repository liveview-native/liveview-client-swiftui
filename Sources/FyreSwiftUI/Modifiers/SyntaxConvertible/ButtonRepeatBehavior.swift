import SwiftUI

extension ButtonRepeatBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ButtonRepeatBehavior") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "enabled": self = .enabled
        case "disabled": self = .disabled
        default: return nil
        }
    }
}

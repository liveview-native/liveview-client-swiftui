#if os(macOS)
import SwiftUI

extension SpringLoadingBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "SpringLoadingBehavior") else {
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
#endif

import SwiftUI

@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
extension ScrollBounceBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ScrollBounceBehavior") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "always": self = .always
        case "basedOnSize": self = .basedOnSize
        default: return nil
        }
    }
}

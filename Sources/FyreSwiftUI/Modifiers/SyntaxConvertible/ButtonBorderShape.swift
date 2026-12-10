import SwiftUI

extension ButtonBorderShape: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ButtonBorderShape") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "capsule": self = .capsule
        case "roundedRectangle": self = .roundedRectangle
        case "circle": if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            self = .circle
        } else {
            return nil
        }
        default: return nil
        }
    }
}

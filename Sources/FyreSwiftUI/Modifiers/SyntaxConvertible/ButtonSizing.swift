import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension ButtonSizing: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ButtonSizing") else {
            return nil
        }

        switch name {
        case "automatic":
            self = .automatic
        case "fitted":
            self = .fitted
        case "flexible":
            self = .flexible
        default:
            return nil
        }
    }
}

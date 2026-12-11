import SwiftUI

extension ContentMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ContentMode") else {
            return nil
        }

        switch name {
        case "fill":
            self = .fill
        case "fit":
            self = .fit
        default:
            return nil
        }
    }
}

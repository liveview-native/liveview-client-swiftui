import SwiftUI

extension AnyHashable: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Try parsing as String first
        if let string = String(syntax: syntax) {
            self = AnyHashable(string)
            return
        }

        // Try parsing as Bool
        if let bool = Bool(syntax: syntax) {
            self = AnyHashable(bool)
            return
        }

        // Try parsing as Int
        if let int = Int(syntax: syntax) {
            self = AnyHashable(int)
            return
        }

        // Try parsing as finite Double (rejects .infinity / -.infinity / NaN)
        if let double = Double(finiteSyntax: syntax) {
            self = AnyHashable(double)
            return
        }

        return nil
    }
}

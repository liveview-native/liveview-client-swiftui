import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SymbolVariableValueMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "SymbolVariableValueMode") else {
            return nil
        }

        switch name {
        case "color": self = .color
        case "draw": self = .draw
        default: return nil
        }
    }
}

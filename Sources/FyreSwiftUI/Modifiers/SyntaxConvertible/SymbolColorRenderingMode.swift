import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SymbolColorRenderingMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "SymbolColorRenderingMode") else {
            return nil
        }

        switch name {
        case "flat": self = .flat
        case "gradient": self = .gradient
        default: return nil
        }
    }
}

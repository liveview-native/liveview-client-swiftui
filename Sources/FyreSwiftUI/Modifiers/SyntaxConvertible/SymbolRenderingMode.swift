import SwiftUI

extension SymbolRenderingMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "SymbolRenderingMode") else {
            return nil
        }

        switch name {
        case "monochrome": self = .monochrome
        case "multicolor": self = .multicolor
        case "hierarchical": self = .hierarchical
        case "palette": self = .palette
        default: return nil
        }
    }
}

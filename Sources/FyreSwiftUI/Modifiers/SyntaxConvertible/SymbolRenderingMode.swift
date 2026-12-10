import SwiftUI

extension SymbolRenderingMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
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

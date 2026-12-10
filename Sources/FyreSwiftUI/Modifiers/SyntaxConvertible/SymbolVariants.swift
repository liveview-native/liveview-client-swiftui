import SwiftUI

extension SymbolVariants: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained variants such as `.circle.fill` or `SymbolVariants.square.slash`.
        var chainedNames: [String] = []
        var current: ModifierExpr = syntax

        while case .member(let base?, let name) = current {
            if let basePath = base.dottedIdentifierPath,
               ModifierExpr.matchesAllowedTypePath(basePath, allowedTypes: ["SymbolVariants"]) {
                break
            }
            chainedNames.append(name)
            current = base
        }

        guard let rootName = current.memberName(allowingBase: "SymbolVariants") else {
            return nil
        }

        var result: SymbolVariants
        switch rootName {
        case "none": result = .none
        case "circle": result = .circle
        case "square": result = .square
        case "rectangle": result = .rectangle
        case "fill": result = .fill
        case "slash": result = .slash
        default: return nil
        }

        for name in chainedNames.reversed() {
            switch name {
            case "circle": result = result.circle
            case "square": result = result.square
            case "rectangle": result = result.rectangle
            case "fill": result = result.fill
            case "slash": result = result.slash
            default: return nil
            }
        }

        self = result
    }
}

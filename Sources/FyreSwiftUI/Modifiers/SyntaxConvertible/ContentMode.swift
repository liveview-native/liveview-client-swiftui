import SwiftUI

extension ContentMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax
        else { return nil }
        
        if base == nil {
            switch name {
            case "fill":
                self = .fill
            case "fit":
                self = .fit
            default:
                return nil
            }
        } else {
            // FIXME: Handle base name
            return nil
        }
    }
}

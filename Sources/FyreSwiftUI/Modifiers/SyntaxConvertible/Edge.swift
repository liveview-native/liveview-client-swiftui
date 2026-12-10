import SwiftUI

extension Edge.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax
        else { return nil }
        
        if base == nil {
            switch name {
            case "top":
                self = .top
            case "leading":
                self = .leading
            case "bottom":
                self = .bottom
            case "trailing":
                self = .trailing
            case "horizontal":
                self = .horizontal
            case "vertical":
                self = .vertical
            case "all":
                self = .all
            default:
                return nil
            }
        } else {
            // FIXME: Handle base name
            return nil
        }
    }
}

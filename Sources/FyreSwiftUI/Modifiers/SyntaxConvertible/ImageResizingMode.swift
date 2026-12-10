import SwiftUI

extension SwiftUICore.Image.ResizingMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let memberName) = syntax else {
            return nil
        }

        switch memberName {
        case "stretch":
            self = .stretch
        case "tile":
            self = .tile
        default:
            return nil
        }
    }
}

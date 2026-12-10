import SwiftUI

extension HorizontalEdge: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(.none, let name) = syntax else {
            return nil
        }

        switch name {
        case "leading":
            self = .leading
        case "trailing":
            self = .trailing
        default:
            return nil
        }
    }
}

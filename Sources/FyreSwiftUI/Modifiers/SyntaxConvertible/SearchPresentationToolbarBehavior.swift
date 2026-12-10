import SwiftUI

extension SwiftUI.SearchPresentationToolbarBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "avoidHidingContent": self = .avoidHidingContent
        default: return nil
        }
    }
}

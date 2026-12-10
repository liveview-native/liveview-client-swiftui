import SwiftUI

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
extension HandGestureShortcut: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "primaryAction": self = .primaryAction
        default: return nil
        }
    }
}
#endif

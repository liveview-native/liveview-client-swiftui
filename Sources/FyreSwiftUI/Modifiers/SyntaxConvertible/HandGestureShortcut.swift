import SwiftUI

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
extension HandGestureShortcut: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "HandGestureShortcut") else {
            return nil
        }

        switch name {
        case "primaryAction": self = .primaryAction
        default: return nil
        }
    }
}
#endif

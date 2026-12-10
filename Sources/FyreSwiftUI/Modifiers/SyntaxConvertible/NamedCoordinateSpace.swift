import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension NamedCoordinateSpace: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "NamedCoordinateSpace") else {
            return nil
        }

        switch name {
        case "scrollView": self = .scrollView
        default: return nil
        }
    }
}

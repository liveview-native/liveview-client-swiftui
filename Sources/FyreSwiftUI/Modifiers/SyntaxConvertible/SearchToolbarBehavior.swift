import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SearchToolbarBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "SearchToolbarBehavior") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        #if os(iOS) || os(visionOS)
        case "minimize": self = .minimize
        #endif
        default: return nil
        }
    }
}

import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ContentMarginPlacement: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ContentMarginPlacement") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "scrollContent": self = .scrollContent
        case "scrollIndicators": self = .scrollIndicators
        default: return nil
        }
    }
}

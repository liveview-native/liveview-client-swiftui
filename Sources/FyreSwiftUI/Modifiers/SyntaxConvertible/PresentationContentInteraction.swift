import SwiftUI

@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
extension PresentationContentInteraction: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "PresentationContentInteraction") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "resizes": self = .resizes
        case "scrolls": self = .scrolls
        default: return nil
        }
    }
}

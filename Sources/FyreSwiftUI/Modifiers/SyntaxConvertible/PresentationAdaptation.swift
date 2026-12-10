import SwiftUI

@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
extension PresentationAdaptation: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "PresentationAdaptation") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "none": self = .none
        case "popover": self = .popover
        case "sheet": self = .sheet
        case "fullScreenCover": self = .fullScreenCover
        default: return nil
        }
    }
}

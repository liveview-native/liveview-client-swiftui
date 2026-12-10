import SwiftUI

#if os(iOS) || os(macOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, visionOS 2.4, *)
extension WritingToolsBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "WritingToolsBehavior") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        case "complete": self = .complete
        case "limited": self = .limited
        case "disabled": self = .disabled
        default: return nil
        }
    }
}
#endif

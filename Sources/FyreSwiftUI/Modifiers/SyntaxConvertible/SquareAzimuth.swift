#if os(visionOS)
import SwiftUI

@available(visionOS 2.0, *)
extension SquareAzimuth.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "all": self = .all
        case "front": self = .front
        case "back": self = .back
        case "left": self = .left
        case "right": self = .right
        default: return nil
        }
    }
}
#endif

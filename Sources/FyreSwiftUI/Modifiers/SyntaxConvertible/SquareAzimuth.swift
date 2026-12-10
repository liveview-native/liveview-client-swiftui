#if os(visionOS)
import SwiftUI

@available(visionOS 2.0, *)
extension SquareAzimuth.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = SquareAzimuth.Set()
            for element in elements {
                guard let azimuth = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(azimuth)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> SquareAzimuth.Set? {
        guard let name = syntax.memberName(allowingBase: "SquareAzimuth.Set") else {
            return nil
        }

        switch name {
        case "all": return .all
        case "front": return .front
        case "back": return .back
        case "left": return .left
        case "right": return .right
        default: return nil
        }
    }
}
#endif

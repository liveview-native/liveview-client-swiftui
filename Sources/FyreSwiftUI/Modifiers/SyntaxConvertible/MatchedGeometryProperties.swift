import SwiftUI

extension MatchedGeometryProperties: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = MatchedGeometryProperties()
            for element in elements {
                guard let prop = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(prop)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> MatchedGeometryProperties? {
        guard let name = syntax.memberName(allowingBase: "MatchedGeometryProperties") else {
            return nil
        }

        switch name {
        case "frame": return .frame
        case "position": return .position
        case "size": return .size
        default: return nil
        }
    }
}

import SwiftUI

extension Edge.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = Edge.Set()
            for element in elements {
                guard let edge = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(edge)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> Edge.Set? {
        guard let name = syntax.memberName(allowingBase: "Edge.Set") else {
            return nil
        }

        switch name {
        case "top":
            return .top
        case "leading":
            return .leading
        case "bottom":
            return .bottom
        case "trailing":
            return .trailing
        case "horizontal":
            return .horizontal
        case "vertical":
            return .vertical
        case "all":
            return .all
        default:
            return nil
        }
    }
}

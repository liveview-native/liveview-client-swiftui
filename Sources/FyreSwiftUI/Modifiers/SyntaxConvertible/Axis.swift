import SwiftUI

extension Axis: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Axis")
        else { return nil }

        switch name {
        case "horizontal":
            self = .horizontal
        case "vertical":
            self = .vertical
        default:
            return nil
        }
    }
}

extension Axis.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = Axis.Set()
            for element in elements {
                guard let axis = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(axis)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> Axis.Set? {
        guard let name = syntax.memberName(allowingBase: "Axis.Set")
        else { return nil }

        switch name {
        case "horizontal":
            return .horizontal
        case "vertical":
            return .vertical
        default:
            return nil
        }
    }
}

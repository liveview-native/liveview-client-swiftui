import SwiftUI

extension RedactionReasons: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = RedactionReasons()
            for element in elements {
                guard let reason = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(reason)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> RedactionReasons? {
        guard let name = syntax.memberName(allowingBase: "RedactionReasons") else {
            return nil
        }

        switch name {
        case "placeholder": return .placeholder
        case "privacy": return .privacy
        case "invalidated":
            if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
                return .invalidated
            } else {
                return nil
            }
        default: return nil
        }
    }
}

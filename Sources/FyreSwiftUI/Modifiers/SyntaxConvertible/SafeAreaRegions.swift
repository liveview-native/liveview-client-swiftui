import SwiftUI

extension SafeAreaRegions: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = SafeAreaRegions()
            for element in elements {
                guard let region = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(region)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> SafeAreaRegions? {
        guard let name = syntax.memberName(allowingBase: "SafeAreaRegions") else {
            return nil
        }

        switch name {
        case "all": return .all
        case "container": return .container
        case "keyboard": return .keyboard
        default: return nil
        }
    }
}

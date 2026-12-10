import SwiftUI

extension SwiftUI.AccessibilityActionKind: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Try parsing as a member access (e.g., .default, .escape)
        if let name = syntax.memberName(allowingBase: "AccessibilityActionKind") {
            switch name {
            case "default":
                self = .default
            case "escape":
                self = .escape
            #if !os(macOS)
            case "magicTap":
                self = .magicTap
            #endif
            default:
                return nil
            }
            return
        }

        // Try parsing as a string literal (e.g., "label", "content")
        if let string = String(syntax: syntax) {
            switch string {
            case "default":
                self = .default
            case "escape":
                self = .escape
            #if !os(macOS)
            case "magicTap":
                self = .magicTap
            #endif
            default:
                return nil
            }
            return
        }

        return nil
    }
}

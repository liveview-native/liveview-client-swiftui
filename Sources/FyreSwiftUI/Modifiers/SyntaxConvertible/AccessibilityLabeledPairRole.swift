import SwiftUI

extension SwiftUI.AccessibilityLabeledPairRole: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Try parsing as a member access (e.g., .label, .content)
        if let name = syntax.memberName(allowingBase: "AccessibilityLabeledPairRole") {
            switch name {
            case "label":
                self = .label
            case "content":
                self = .content
            default:
                return nil
            }
            return
        }

        // Try parsing as a string literal (e.g., "label", "content")
        if let string = String(syntax: syntax) {
            switch string {
            case "label":
                self = .label
            case "content":
                self = .content
            default:
                return nil
            }
            return
        }

        return nil
    }
}

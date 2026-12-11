import SwiftUI

extension Alignment: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "Alignment") {
            switch name {
            case "bottom":
                self = .bottom
            case "bottomLeading":
                self = .bottomLeading
            case "bottomTrailing":
                self = .bottomTrailing
            case "center":
                self = .center
            case "centerFirstTextBaseline":
                self = .centerFirstTextBaseline
            case "centerLastTextBaseline":
                self = .centerLastTextBaseline
            case "leading":
                self = .leading
            case "leadingFirstTextBaseline":
                self = .leadingFirstTextBaseline
            case "leadingLastTextBaseline":
                self = .leadingLastTextBaseline
            case "top":
                self = .top
            case "topLeading":
                self = .topLeading
            case "topTrailing":
                self = .topTrailing
            case "trailing":
                self = .trailing
            case "trailingFirstTextBaseline":
                self = .trailingFirstTextBaseline
            case "trailingLastTextBaseline":
                self = .trailingLastTextBaseline
            default:
                return nil
            }
            return
        }

        if let name = syntax.memberName(allowingBase: "HorizontalAlignment") {
            switch name {
            case "leading":
                self = .leading
            case "center":
                self = .center
            case "trailing":
                self = .trailing
            default:
                return nil
            }
            return
        }

        if let name = syntax.memberName(allowingBase: "VerticalAlignment") {
            switch name {
            case "top":
                self = .top
            case "center":
                self = .center
            case "bottom":
                self = .bottom
            case "firstTextBaseline":
                self = .centerFirstTextBaseline
            case "lastTextBaseline":
                self = .centerLastTextBaseline
            default:
                return nil
            }
            return
        }

        return nil
    }
}

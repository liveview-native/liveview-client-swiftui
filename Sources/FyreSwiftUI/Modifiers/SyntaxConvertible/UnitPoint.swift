import SwiftUI

extension UnitPoint: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access expressions like .center, UnitPoint.topLeading, etc.
        if case .member(let base, let name) = syntax {
            guard base == nil || base?.identifierName == "UnitPoint" else { return nil }

            switch name {
            case "zero": self = .zero
            case "center": self = .center
            case "leading": self = .leading
            case "trailing": self = .trailing
            case "top": self = .top
            case "bottom": self = .bottom
            case "topLeading": self = .topLeading
            case "topTrailing": self = .topTrailing
            case "bottomLeading": self = .bottomLeading
            case "bottomTrailing": self = .bottomTrailing
            default: return nil
            }
            return
        }

        // Handle UnitPoint(x: 0.5, y: 0.5) or .init(x: 0.5, y: 0.5)
        if case .call(let funcCall) = syntax {
            let isValidCall: Bool
            switch funcCall.callee {
            case .identifier("UnitPoint"):
                isValidCall = true
            case .member(let base, "init"):
                isValidCall = base == nil || base?.identifierName == "UnitPoint"
            default:
                isValidCall = false
            }

            guard isValidCall,
                  funcCall.arguments.count == 2,
                  let xArg = funcCall.argument(named: "x"),
                  let x = CGFloat(syntax: xArg.expression),
                  let yArg = funcCall.argument(named: "y"),
                  let y = CGFloat(syntax: yArg.expression),
                  x.isFinite, y.isFinite else {
                return nil
            }
            self = UnitPoint(x: x, y: y)
            return
        }

        return nil
    }
}

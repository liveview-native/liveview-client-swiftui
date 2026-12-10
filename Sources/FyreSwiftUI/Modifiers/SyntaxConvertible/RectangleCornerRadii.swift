import SwiftUI

extension RectangleCornerRadii: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .call(let functionCall) = syntax,
              functionCall.isInitializerCall(for: "RectangleCornerRadii") else {
            return nil
        }

        var topLeading: CGFloat?
        var bottomLeading: CGFloat?
        var bottomTrailing: CGFloat?
        var topTrailing: CGFloat?

        for arg in functionCall.arguments {
            switch arg.label {
            case "topLeading":
                guard topLeading == nil, let v = CGFloat(nonNegativeFiniteSyntax: arg.expression) else { return nil }
                topLeading = v
            case "bottomLeading":
                guard bottomLeading == nil, let v = CGFloat(nonNegativeFiniteSyntax: arg.expression) else { return nil }
                bottomLeading = v
            case "bottomTrailing":
                guard bottomTrailing == nil, let v = CGFloat(nonNegativeFiniteSyntax: arg.expression) else { return nil }
                bottomTrailing = v
            case "topTrailing":
                guard topTrailing == nil, let v = CGFloat(nonNegativeFiniteSyntax: arg.expression) else { return nil }
                topTrailing = v
            default:
                return nil
            }
        }

        self.init(
            topLeading: topLeading ?? 0,
            bottomLeading: bottomLeading ?? 0,
            bottomTrailing: bottomTrailing ?? 0,
            topTrailing: topTrailing ?? 0
        )
    }
}

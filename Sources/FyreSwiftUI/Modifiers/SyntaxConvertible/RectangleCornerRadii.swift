import SwiftUI

extension RectangleCornerRadii: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .call(let functionCall) = syntax else {
            return nil
        }

        let isValidCall: Bool
        switch functionCall.callee {
        case .member(let base, "init"):
            isValidCall = base == nil
        case .identifier("RectangleCornerRadii"):
            isValidCall = true
        default:
            isValidCall = false
        }

        guard isValidCall else {
            return nil
        }

        let topLeading = Self.sanitizeCornerRadius(functionCall.argument(named: "topLeading", default: 0))
        let bottomLeading = Self.sanitizeCornerRadius(functionCall.argument(named: "bottomLeading", default: 0))
        let bottomTrailing = Self.sanitizeCornerRadius(functionCall.argument(named: "bottomTrailing", default: 0))
        let topTrailing = Self.sanitizeCornerRadius(functionCall.argument(named: "topTrailing", default: 0))

        self.init(
            topLeading: topLeading,
            bottomLeading: bottomLeading,
            bottomTrailing: bottomTrailing,
            topTrailing: topTrailing
        )
    }

    private static func sanitizeCornerRadius(_ value: CGFloat) -> CGFloat {
        value.isFinite ? max(0, value) : 0
    }
}

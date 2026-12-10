import SwiftUI

extension CGSize: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle .zero / CGSize.zero
        if case .member(let base, "zero") = syntax {
            if base == nil || base?.identifierName == "CGSize" {
                self = .zero
                return
            }
            return nil
        }

        // Handle CGSize(width: 100, height: 200) or .init(width: 100, height: 200)
        guard case .call(let functionCall) = syntax else { return nil }

        let isValidCall: Bool
        switch functionCall.callee {
        case .member(let base, let name):
            isValidCall = name == "init" && (base == nil || base?.identifierName == "CGSize")
        case .identifier(let name):
            isValidCall = name == "CGSize"
        default:
            isValidCall = false
        }

        guard isValidCall, functionCall.arguments.count == 2 else { return nil }

        guard let widthArg = functionCall.argument(named: "width"),
              let heightArg = functionCall.argument(named: "height"),
              let width = CGFloat(syntax: widthArg.expression),
              let height = CGFloat(syntax: heightArg.expression),
              width.isFinite, height.isFinite
        else { return nil }

        self = CGSize(width: width, height: height)
    }
}

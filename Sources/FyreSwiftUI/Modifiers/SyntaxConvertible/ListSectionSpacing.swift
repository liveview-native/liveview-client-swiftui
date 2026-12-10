import SwiftUI

#if os(iOS) || os(watchOS) || os(visionOS)
@available(iOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension ListSectionSpacing: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function calls like .custom(10) or ListSectionSpacing.custom(10)
        if case .call(let call) = syntax,
           call.callee.memberName(allowingBase: "ListSectionSpacing") == "custom",
           call.arguments.count == 1,
           let firstArg = call.unlabeledArgument(at: 0),
           let spacing = CGFloat(nonNegativeFiniteSyntax: firstArg.expression) {
            self = .custom(spacing)
            return
        }

        // Handle static properties like .default, .compact
        guard let name = syntax.memberName(allowingBase: "ListSectionSpacing") else {
            return nil
        }

        switch name {
        case "default": self = .default
        case "compact": self = .compact
        default: return nil
        }
    }
}
#endif

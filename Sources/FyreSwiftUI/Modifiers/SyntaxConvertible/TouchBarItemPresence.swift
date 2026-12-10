import SwiftUI

#if os(macOS)
extension TouchBarItemPresence: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // TouchBarItemPresence is created via static factory methods that take an ID:
        // .default(id), .optional(id), .required(id)
        guard case .call(let functionCall) = syntax,
              let name = functionCall.callee.memberName(allowingBase: "TouchBarItemPresence"),
              functionCall.arguments.count == 1,
              let idArg = functionCall.unlabeledArgument(at: 0),
              let id = String(syntax: idArg.expression) else {
            return nil
        }

        switch name {
        case "default": self = .default(id)
        case "optional": self = .optional(id)
        case "required": self = .required(id)
        default: return nil
        }
    }
}
#endif

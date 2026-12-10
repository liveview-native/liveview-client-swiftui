import SwiftUI

#if !os(tvOS) && !os(watchOS)
extension PaletteSelectionEffect: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "PaletteSelectionEffect") {
            switch name {
            case "automatic":
                self = .automatic
                return
            case "custom":
                self = .custom
                return
            default:
                return nil
            }
        }

        if case .call(let call) = syntax,
           call.callee.memberName(allowingBase: "PaletteSelectionEffect") == "symbolVariant",
           call.arguments.count == 1,
           let arg = call.unlabeledArgument(at: 0),
           let variant = SymbolVariants(syntax: arg.expression) {
            self = .symbolVariant(variant)
            return
        }

        return nil
    }
}
#endif

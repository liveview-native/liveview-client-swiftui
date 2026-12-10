import SwiftUI

@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, *)
extension PresentationBackgroundInteraction: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access like .automatic, .enabled, .disabled
        if let name = syntax.memberName(allowingBase: "PresentationBackgroundInteraction") {
            switch name {
            case "automatic": self = .automatic
            case "enabled": self = .enabled
            case "disabled": self = .disabled
            default: return nil
            }
            return
        }

        // Handle function calls like .enabled(upThrough: .medium)
        if case .call(let functionCall) = syntax,
           functionCall.callee.memberName(allowingBase: "PresentationBackgroundInteraction") == "enabled",
           functionCall.arguments.count == 1,
           let upThroughArg = functionCall.argument(named: "upThrough"),
           let detent = PresentationDetent(syntax: upThroughArg.expression) {
            self = .enabled(upThrough: detent)
            return
        }

        return nil
    }
}

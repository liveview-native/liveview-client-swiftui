import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension TypesettingLanguage: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access like .automatic or TypesettingLanguage.automatic
        if let name = syntax.memberName(allowingBase: "TypesettingLanguage") {
            switch name {
            case "automatic":
                self = .automatic
                return
            default:
                return nil
            }
        }

        // Handle function calls like .explicit(Locale.Language("en")) or TypesettingLanguage.explicit("ja")
        if case .call(let functionCall) = syntax,
           functionCall.callee.memberName(allowingBase: "TypesettingLanguage") == "explicit",
           functionCall.arguments.count == 1,
           let firstArg = functionCall.unlabeledArgument(at: 0),
           let language = Locale.Language(syntax: firstArg.expression) {
            self = .explicit(language)
            return
        }

        return nil
    }
}

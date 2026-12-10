import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension TypesettingLanguage: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access like .automatic
        if case .member(_, let name) = syntax {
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
           case .member(_, "explicit") = functionCall.callee,
           let firstArg = functionCall.arguments.first,
           let language = Locale.Language(syntax: firstArg.expression) {
            self = .explicit(language)
            return
        }

        return nil
    }
}

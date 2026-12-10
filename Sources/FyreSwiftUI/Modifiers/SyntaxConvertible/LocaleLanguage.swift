import Foundation

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension Locale.Language: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Parse string literals like "en", "ja", "ar", etc.
        if let identifier = String(syntax: syntax) {
            self.init(identifier: identifier)
            return
        }

        // Parse function calls like Locale.Language("en"), Locale.Language(identifier: "en"), or Language("en")
        if case .call(let call) = syntax,
           call.isInitializerCall(for: ["Locale.Language", "Language", "Foundation.Locale.Language"]),
           call.arguments.count == 1,
           let firstArg = call.arguments.first,
           (firstArg.label == nil || firstArg.label == "identifier"),
           let identifier = String(syntax: firstArg.expression) {
            self.init(identifier: identifier)
            return
        }

        return nil
    }
}

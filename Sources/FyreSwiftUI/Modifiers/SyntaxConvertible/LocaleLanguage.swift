import Foundation

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension Locale.Language: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Parse string literals like "en", "ja", "ar", etc.
        if let identifier = String(syntax: syntax) {
            self.init(identifier: identifier)
            return
        }

        // Parse function calls like Locale.Language("en") or Language("en")
        if case .call(let call) = syntax,
           let firstArg = call.arguments.first,
           let identifier = String(syntax: firstArg.expression) {
            self.init(identifier: identifier)
            return
        }

        return nil
    }
}

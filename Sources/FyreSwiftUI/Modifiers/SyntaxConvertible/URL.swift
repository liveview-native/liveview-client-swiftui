import Foundation

extension URL: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle URL(string: "...") or URL(fileURLWithPath: "...")
        if case .call(let functionCall) = syntax {
            // Check if this is a URL initializer
            guard functionCall.name == "URL" else { return nil }

            // Try URL(string:)
            if let stringArg = functionCall.argument(named: "string"),
               let urlString = String(syntax: stringArg.expression),
               let url = URL(string: urlString) {
                self = url
                return
            }

            // Try URL(fileURLWithPath:)
            if let pathArg = functionCall.argument(named: "fileURLWithPath"),
               let path = String(syntax: pathArg.expression) {
                self = URL(fileURLWithPath: path)
                return
            }

            // Try unlabeled first argument (e.g., URL("https://..."))
            if let firstArg = functionCall.arguments.first,
               firstArg.label == nil,
               let urlString = String(syntax: firstArg.expression),
               let url = URL(string: urlString) {
                self = url
                return
            }
        }

        // Handle simple string literal as URL
        if let urlString = String(syntax: syntax),
           let url = URL(string: urlString) {
            self = url
            return
        }

        return nil
    }
}

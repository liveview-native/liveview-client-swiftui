import Foundation

extension URL: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle URL(string: "...") and URL("https://...").
        // Explicitly reject URL(fileURLWithPath:) and dangerous schemes (file://, javascript:, data:, etc.).
        if case .call(let functionCall) = syntax {
            guard functionCall.isInitializerCall(for: ["URL", "Foundation.URL"]),
                  functionCall.arguments.count == 1 else {
                return nil
            }

            if let stringArg = functionCall.argument(named: "string"),
               let urlString = String(syntax: stringArg.expression),
               let url = FyreNode.sanitizedURL(
                   from: urlString,
                   allowedSchemes: FyreNode.linkAllowedURLSchemes
               ) {
                self = url
                return
            }

            if let firstArg = functionCall.unlabeledArgument(at: 0),
               let urlString = String(syntax: firstArg.expression),
               let url = FyreNode.sanitizedURL(
                   from: urlString,
                   allowedSchemes: FyreNode.linkAllowedURLSchemes
               ) {
                self = url
                return
            }

            return nil
        }

        // Handle simple string literal as URL with allowlisted schemes.
        if let urlString = String(syntax: syntax),
           let url = FyreNode.sanitizedURL(
               from: urlString,
               allowedSchemes: FyreNode.linkAllowedURLSchemes
           ) {
            self = url
            return
        }

        return nil
    }
}

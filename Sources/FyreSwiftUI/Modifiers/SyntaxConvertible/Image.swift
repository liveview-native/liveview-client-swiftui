import SwiftUI

extension SwiftUICore.Image: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function call expressions (e.g., Image(systemName: "star"), Image("assetName"))
        guard case .call(let call) = syntax,
              case .identifier("Image") = call.callee else {
            return nil
        }

        // Image(systemName: String)
        if let systemNameArg: ModifierArgument = call.argument(named: "systemName"),
           let systemName = String(syntax: systemNameArg.expression) {
            self = Image(systemName: systemName)
            return
        }

        // Image(_ name: String) - named asset
        if let firstArg = call.unlabeledArgument(at: 0),
           let assetName = String(syntax: firstArg.expression) {
            self = Image(assetName)
            return
        }

        return nil
    }
}

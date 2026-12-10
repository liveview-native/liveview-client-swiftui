import SwiftUI

extension Gradient.Stop: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Parse Gradient.Stop(color: .red, location: 0.5)
        // or .init(color: .red, location: 0.5)
        guard case .call(let call) = syntax else {
            return nil
        }

        // Check it's a Gradient.Stop or .init call
        let calledExpr = call.callee.trimmedDescription
        guard calledExpr == "Gradient.Stop" || calledExpr == ".init" else {
            return nil
        }

        guard let colorArg: ModifierArgument = call.argument(named: "color"),
              let color = Color(syntax: colorArg.expression),
              let locationArg: ModifierArgument = call.argument(named: "location"),
              let location = CGFloat(syntax: locationArg.expression) else {
            return nil
        }

        self = Gradient.Stop(color: color, location: location)
    }
}

// Helper to parse arrays of colors or stops
extension Array: SyntaxConvertible where Element: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Parse array literal [element1, element2, ...]
        guard case .array(let elements) = syntax else {
            return nil
        }

        var result: [Element] = []
        result.reserveCapacity(elements.count)
        for element in elements {
            guard let value = Element(syntax: element) else {
                return nil
            }
            result.append(value)
        }
        self = result
    }
}

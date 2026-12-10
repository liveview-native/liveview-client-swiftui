import SwiftUI

#if os(iOS) || os(watchOS) || os(visionOS)
@available(iOS 17.0, watchOS 10.0, visionOS 1.0, *)
extension ListSectionSpacing: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function calls like .custom(10)
        if case .call(let call) = syntax,
           case .member(_, "custom") = call.callee,
           let spacing = call.arguments.first.flatMap({ CGFloat(syntax: $0.expression) }) {
            self = .custom(spacing)
            return
        }

        // Handle static properties like .default, .compact
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "default": self = .default
        case "compact": self = .compact
        default: return nil
        }
    }
}
#endif

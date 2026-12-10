import SwiftUI

#if os(visionOS)
extension OrnamentAttachmentAnchor: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function call syntax like .scene(.bottom) or .scene(.leading)
        guard case .call(let call) = syntax,
              case .member(.none, "scene") = call.callee,
              let firstArg = call.arguments.first,
              case .member(.none, let anchorName) = firstArg.expression else {
            return nil
        }

        switch anchorName {
        case "bottom":
            self = .scene(.bottom)
        case "top":
            self = .scene(.top)
        case "leading":
            self = .scene(.leading)
        case "trailing":
            self = .scene(.trailing)
        case "topLeading":
            self = .scene(.topLeading)
        case "topTrailing":
            self = .scene(.topTrailing)
        case "bottomLeading":
            self = .scene(.bottomLeading)
        case "bottomTrailing":
            self = .scene(.bottomTrailing)
        default:
            return nil
        }
    }
}
#endif

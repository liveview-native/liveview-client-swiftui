import SwiftUI

#if os(visionOS)
extension OrnamentAttachmentAnchor: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle function call syntax like .scene(.bottom) or OrnamentAttachmentAnchor.scene(.leading)
        guard case .call(let call) = syntax,
              call.callee.memberName(allowingBase: "OrnamentAttachmentAnchor") == "scene",
              call.arguments.count == 1,
              let firstArg = call.unlabeledArgument(at: 0),
              let anchorName = firstArg.expression.memberName(allowingBase: "UnitPoint") else {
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

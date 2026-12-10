#if os(visionOS)
import SwiftUI

@available(visionOS 2.0, *)
extension VolumeViewpointUpdateStrategy: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "VolumeViewpointUpdateStrategy") else {
            return nil
        }

        switch name {
        case "supported": self = .supported
        default: return nil
        }
    }
}
#endif

import SwiftUI

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ContainerBackgroundPlacement: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ContainerBackgroundPlacement") else {
            return nil
        }

        switch name {
        #if os(iOS) || os(watchOS)
        case "navigation": self = .navigation
        #endif
        #if os(watchOS)
        case "tabView": self = .tabView
        #endif
        default: return nil
        }
    }
}

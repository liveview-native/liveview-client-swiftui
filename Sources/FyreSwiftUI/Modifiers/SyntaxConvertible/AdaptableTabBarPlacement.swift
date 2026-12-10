import SwiftUI

@available(iOS 18.0, macOS 15.0, tvOS 18.0, watchOS 11.0, visionOS 2.0, *)
extension AdaptableTabBarPlacement: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AdaptableTabBarPlacement") else {
            return nil
        }

        switch name {
        case "automatic": self = .automatic
        #if !os(macOS) && !os(tvOS) && !os(watchOS)
        case "sidebar": self = .sidebar
        #endif
        case "tabBar": self = .tabBar
        default: return nil
        }
    }
}

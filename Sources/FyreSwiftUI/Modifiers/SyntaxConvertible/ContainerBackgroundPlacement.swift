import SwiftUI
import SwiftSyntax

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ContainerBackgroundPlacement: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
            return nil
        }

        let name = memberAccess.declName.baseName.text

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

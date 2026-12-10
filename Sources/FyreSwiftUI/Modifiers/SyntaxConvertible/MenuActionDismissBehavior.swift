import SwiftUI
import SwiftSyntax

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 16.4, macOS 13.3, tvOS 16.4, watchOS 9.4, visionOS 1.0, *)
extension MenuActionDismissBehavior: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
            return nil
        }

        let name = memberAccess.declName.baseName.text

        switch name {
        case "automatic": self = .automatic
        case "enabled": self = .enabled
        #if os(iOS) || os(tvOS) || os(visionOS)
        case "disabled": self = .disabled
        #endif
        default: return nil
        }
    }
}
#endif

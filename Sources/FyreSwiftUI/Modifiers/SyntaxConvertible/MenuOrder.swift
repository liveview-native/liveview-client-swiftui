import SwiftUI
import SwiftSyntax

#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, visionOS 1.0, *)
extension MenuOrder: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
            return nil
        }

        let name = memberAccess.declName.baseName.text

        switch name {
        case "automatic": self = .automatic
        #if os(iOS) || os(visionOS)
        case "priority": self = .priority
        #endif
        case "fixed": self = .fixed
        default: return nil
        }
    }
}
#endif

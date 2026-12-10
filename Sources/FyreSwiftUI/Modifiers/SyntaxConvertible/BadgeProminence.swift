import SwiftUI
import SwiftSyntax

#if !os(watchOS) && !os(tvOS)
extension BadgeProminence: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self) else {
            return nil
        }

        let name = memberAccess.declName.baseName.text

        switch name {
        case "standard": self = .standard
        case "decreased": self = .decreased
        case "increased": self = .increased
        default: return nil
        }
    }
}
#endif

#if os(iOS) || os(macOS)
import SwiftUI
import SwiftSyntax

@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
extension Text.AlignmentStrategy: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self)
        else { return nil }

        if memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            case "default":
                self = .default
            case "layoutBased":
                self = .layoutBased
            case "writingDirectionBased":
                self = .writingDirectionBased
            default:
                return nil
            }
        } else {
            return nil
        }
    }
}
#endif

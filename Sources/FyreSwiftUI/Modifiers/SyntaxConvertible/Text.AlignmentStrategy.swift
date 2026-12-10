import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, visionOS 26.0, watchOS 26.0, *)
extension Text.AlignmentStrategy: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "default":
            self = .default
        case "layoutBased":
            self = .layoutBased
        case "writingDirectionBased":
            self = .writingDirectionBased
        default:
            return nil
        }
    }
}

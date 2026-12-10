#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
import SwiftUI

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *)
extension SwiftUICore.Text.WritingDirectionStrategy: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil
        else { return nil }

        switch name {
        case "layoutBased":
            self = .layoutBased
        case "contentBased":
            self = .contentBased
        case "default":
            self = .default
        default:
            return nil
        }
    }
}
#endif

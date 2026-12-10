import SwiftUI

extension HorizontalAlignment: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(.none, let name) = syntax else {
            return nil
        }

        switch name {
        case "leading":
            self = .leading
        case "center":
            self = .center
        case "trailing":
            self = .trailing
        #if !os(tvOS) && !os(watchOS)
        case "listRowSeparatorLeading":
            self = .listRowSeparatorLeading
        case "listRowSeparatorTrailing":
            self = .listRowSeparatorTrailing
        #endif
        default:
            return nil
        }
    }
}

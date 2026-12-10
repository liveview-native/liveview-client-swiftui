import SwiftUI

/// Simple enum for text selectability that can be parsed from syntax
public enum TextSelectabilityValue: SyntaxConvertible, Sendable {
    case enabled
    case disabled

    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "enabled": self = .enabled
        case "disabled": self = .disabled
        default: return nil
        }
    }
}

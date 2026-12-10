extension TaskPriority: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard case .member(_, let name) = syntax else {
            return nil
        }

        switch name {
        case "high": self = .high
        case "medium": self = .medium
        case "low": self = .low
        case "background": self = .background
        case "userInitiated": self = .userInitiated
        case "utility": self = .utility
        default: return nil
        }
    }
}

extension TaskPriority: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBases: ["TaskPriority", "Swift.TaskPriority"]) else {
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

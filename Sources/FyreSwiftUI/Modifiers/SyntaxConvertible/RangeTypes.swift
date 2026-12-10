import SwiftUI

// MARK: - PartialRangeFrom<Int>
// Supports: 5... (5 or more)
extension PartialRangeFrom<Int>: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Look for postfix "..." operator, e.g., 5...
        if case .postfix(let operand, "...") = syntax,
           let lowerBound = Int(syntax: operand) {
            self = lowerBound...
            return
        }
        return nil
    }
}

// MARK: - PartialRangeThrough<Int>
// Supports: ...5 (up to and including 5)
extension PartialRangeThrough<Int>: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Look for prefix "..." operator, e.g., ...5
        if case .prefix("...", let operand) = syntax,
           let upperBound = Int(syntax: operand) {
            self = ...upperBound
            return
        }
        return nil
    }
}

// MARK: - ClosedRange<Int>
// Supports: 2...5 (2 to 5 inclusive)
extension ClosedRange<Int>: SyntaxConvertible where Bound == Int {
    public init?(syntax: ModifierExpr) {
        // Look for infix "..." operator, e.g., 2...5
        if case .infix(let lhs, "...", let rhs) = syntax,
           let lowerBound = Int(syntax: lhs),
           let upperBound = Int(syntax: rhs),
           lowerBound <= upperBound {
            self = lowerBound...upperBound
            return
        }
        return nil
    }
}

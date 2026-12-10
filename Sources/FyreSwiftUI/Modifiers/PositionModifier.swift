import SwiftUI
/// Modifier for positioning a view at a specific point.
///
/// Usage:
/// ```html
/// <text modifiers="position(x: 100, y: 200)">
/// <text modifiers="position(CGPoint(x: 100, y: 200))">
/// ```
public enum PositionModifier: @unchecked Sendable {
    case positionPoint(CGPoint)
    case position(x: CGFloat, y: CGFloat)
}

extension PositionModifier: RuntimeViewModifier {
    public static var baseName: String { "position" }

    public init(syntax: ModifierCall) throws {
        if let firstUnlabeled = syntax.unlabeledArgument(at: 0) {
            try syntax.validateArguments(
                allowedLabels: [],
                maxUnlabeled: 1,
                modifier: "PositionModifier"
            )
            guard let point = CGPoint(syntax: firstUnlabeled.expression),
                  point.x.isFinite, point.y.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "PositionModifier",
                    argument: "position",
                    reason: "expected a finite CGPoint"
                )
            }
            self = .positionPoint(point)
            return
        }

        try syntax.validateArguments(
            allowedLabels: ["x", "y"],
            maxUnlabeled: 0,
            modifier: "PositionModifier"
        )
        let x: CGFloat = try syntax.parseDefaultArgument(named: "x", default: 0, modifier: "PositionModifier")
        let y: CGFloat = try syntax.parseDefaultArgument(named: "y", default: 0, modifier: "PositionModifier")
        guard x.isFinite else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PositionModifier",
                argument: "x",
                reason: "x coordinate must be finite"
            )
        }
        guard y.isFinite else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "PositionModifier",
                argument: "y",
                reason: "y coordinate must be finite"
            )
        }
        self = .position(x: x, y: y)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .positionPoint(let point):
            _content.position(point)
        case .position(let x, let y):
            _content.position(x: x, y: y)
        }
    }
}

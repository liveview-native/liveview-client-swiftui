import SwiftUI
import SwiftSyntax

/// Shape modifier for trimming shapes by a fractional amount.
public enum TrimModifier: @unchecked Sendable {
    case trim(from: CGFloat, to: CGFloat)
}

extension TrimModifier: RuntimeShapeModifier {
    public static var baseName: String { "trim" }

    public init(syntax: FunctionCallExprSyntax) throws {
        try syntax.validateArguments(allowedLabels: ["from", "to"], maxUnlabeled: 0, modifier: "TrimModifier")
        let rawFrom: CGFloat = try syntax.parseDefaultArgument(named: "from", default: 0, modifier: "TrimModifier")
        let rawTo: CGFloat = try syntax.parseDefaultArgument(named: "to", default: 1, modifier: "TrimModifier")
        guard rawFrom.isFinite else {
            throw ModifierParseError.invalidArgumentValue(modifier: "TrimModifier", argument: "from", reason: "from must be finite")
        }
        guard rawTo.isFinite else {
            throw ModifierParseError.invalidArgumentValue(modifier: "TrimModifier", argument: "to", reason: "to must be finite")
        }
        let clampedFrom = Swift.min(1, Swift.max(0, rawFrom))
        let clampedTo = Swift.min(1, Swift.max(0, rawTo))
        self = .trim(from: Swift.min(clampedFrom, clampedTo), to: Swift.max(clampedFrom, clampedTo))
    }

    public func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .trim(from: let from, to: let to):
            let clampedFrom = from.isFinite ? Swift.min(1, Swift.max(0, from)) : 0
            let clampedTo = to.isFinite ? Swift.min(1, Swift.max(0, to)) : 1
            return .shape(content.trim(from: Swift.min(clampedFrom, clampedTo), to: Swift.max(clampedFrom, clampedTo)))
        }
    }
}

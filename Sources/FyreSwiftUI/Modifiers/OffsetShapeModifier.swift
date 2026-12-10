//
//  OffsetShapeModifier.swift
//  FyreSwiftUI
//

import SwiftUI

/// Shape-specific offset modifier.
/// - `offset(_ offset: CGPoint) -> OffsetShape<Self>`
/// - `offset(_ size: CGSize) -> OffsetShape<Self>`
/// - `offset(x: CGFloat = 0, y: CGFloat = 0) -> OffsetShape<Self>`
@MainActor
enum OffsetShapeModifier: RuntimeShapeModifier {
    case point(CGPoint)
    case xy(x: CGFloat, y: CGFloat)

    static let baseName: String = "offset"

    init(syntax: ModifierCall) throws {
        let args = syntax.arguments

        let hasX = args.contains { $0.label == "x" }
        let hasY = args.contains { $0.label == "y" }

        if hasX || hasY || args.isEmpty {
            try syntax.validateArguments(
                allowedLabels: ["x", "y"],
                maxUnlabeled: 0,
                modifier: "OffsetShapeModifier"
            )
            let x: CGFloat = try syntax.parseDefaultArgument(named: "x", default: 0, modifier: "OffsetShapeModifier")
            let y: CGFloat = try syntax.parseDefaultArgument(named: "y", default: 0, modifier: "OffsetShapeModifier")
            guard x.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OffsetShapeModifier",
                    argument: "x",
                    reason: "x offset must be finite"
                )
            }
            guard y.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OffsetShapeModifier",
                    argument: "y",
                    reason: "y offset must be finite"
                )
            }
            self = .xy(x: x, y: y)
            return
        }

        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "OffsetShapeModifier"
        )
        guard let first = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OffsetShapeModifier", argument: "offset")
        }

        if let point = CGPoint(syntax: first.expression) {
            guard point.x.isFinite, point.y.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OffsetShapeModifier",
                    argument: "offset",
                    reason: "CGPoint coordinates must be finite"
                )
            }
            self = .point(point)
            return
        }

        if let size = CGSize(syntax: first.expression) {
            guard size.width.isFinite, size.height.isFinite else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OffsetShapeModifier",
                    argument: "offset",
                    reason: "CGSize dimensions must be finite"
                )
            }
            self = .xy(x: size.width, y: size.height)
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "OffsetShapeModifier",
            argument: "offset",
            reason: "expected a finite CGPoint or CGSize"
        )
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .point(let point):
            return .shape(AnyShape(content.offset(point)))
        case .xy(let x, let y):
            return .shape(AnyShape(content.offset(x: x, y: y)))
        }
    }
}

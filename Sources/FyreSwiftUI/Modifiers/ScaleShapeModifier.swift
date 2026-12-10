//
//  ScaleShapeModifier.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

/// Shape-specific scale modifier.
/// - `scale(_ scale: CGFloat, anchor: UnitPoint = .center) -> ScaledShape<Self>`
/// - `scale(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> ScaledShape<Self>`
@MainActor
enum ScaleShapeModifier: RuntimeShapeModifier {
    case uniform(scale: CGFloat, anchor: UnitPoint)
    case xy(x: CGFloat, y: CGFloat, anchor: UnitPoint)

    static let baseName: String = "scale"

    init(syntax: FunctionCallExprSyntax) throws {
        let args = syntax.arguments

        let hasX = args.contains { $0.label?.text == "x" }
        let hasY = args.contains { $0.label?.text == "y" }

        if hasX || hasY || (syntax.unlabeledArgument(at: 0) == nil && args.contains { $0.label?.text == "anchor" }) || args.isEmpty {
            try syntax.validateArguments(allowedLabels: ["x", "y", "anchor"], maxUnlabeled: 0, modifier: "ScaleShapeModifier")
            let x: CGFloat = try syntax.parseDefaultArgument(named: "x", default: 1, modifier: "ScaleShapeModifier")
            let y: CGFloat = try syntax.parseDefaultArgument(named: "y", default: 1, modifier: "ScaleShapeModifier")
            guard x.isFinite, y.isFinite else {
                throw ModifierParseError.invalidArgumentValue(modifier: "ScaleShapeModifier", argument: "x/y", reason: "scale factors must be finite")
            }
            let anchor: UnitPoint = try syntax.parseDefaultArgument(named: "anchor", default: .center, modifier: "ScaleShapeModifier")
            self = .xy(x: x, y: y, anchor: anchor)
        } else {
            try syntax.validateArguments(allowedLabels: ["anchor"], maxUnlabeled: 1, modifier: "ScaleShapeModifier")
            guard let first = syntax.unlabeledArgument(at: 0),
                  let scale = CGFloat(syntax: first.expression),
                  scale.isFinite else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ScaleShapeModifier", argument: "scale")
            }
            let anchor: UnitPoint = try syntax.parseDefaultArgument(named: "anchor", default: .center, modifier: "ScaleShapeModifier")
            self = .uniform(scale: scale, anchor: anchor)
        }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .uniform(let scale, let anchor):
            return .shape(AnyShape(content.scale(scale, anchor: anchor)))
        case .xy(let x, let y, let anchor):
            return .shape(AnyShape(content.scale(x: x, y: y, anchor: anchor)))
        }
    }
}

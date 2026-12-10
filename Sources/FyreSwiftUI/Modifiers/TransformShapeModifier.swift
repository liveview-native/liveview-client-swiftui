//
//  TransformShapeModifier.swift
//  FyreSwiftUI
//

import SwiftUI

/// Shape modifier for `transform(_ transform: CGAffineTransform)`
/// Returns a transformed shape.
enum TransformShapeModifier: RuntimeShapeModifier {
    case transform(CGAffineTransform)
    
    static let baseName = "transform"
    
    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["transform"],
            maxUnlabeled: 1,
            modifier: "TransformShapeModifier"
        )
        guard syntax.arguments.count == 1 else {
            throw ModifierParseError.unexpectedArgumentCount(
                modifier: "TransformShapeModifier",
                expected: [1],
                found: syntax.arguments.count
            )
        }
        guard let transformArg = syntax.unlabeledArgument(at: 0) ?? syntax.argument(named: "transform") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TransformShapeModifier", argument: "transform")
        }
        guard let transform = CGAffineTransform(syntax: transformArg.expression),
              transform.a.isFinite, transform.b.isFinite,
              transform.c.isFinite, transform.d.isFinite,
              transform.tx.isFinite, transform.ty.isFinite else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TransformShapeModifier",
                argument: "transform",
                reason: "expected a finite CGAffineTransform"
            )
        }
        self = .transform(transform)
    }
    
    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .transform(let transform):
            return .shape(AnyShape(content.transform(transform)))
        }
    }
}

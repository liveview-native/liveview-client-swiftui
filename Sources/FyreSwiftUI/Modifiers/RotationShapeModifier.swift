//
//  RotationShapeModifier.swift
//  FyreSwiftUI
//

import SwiftUI

/// Shape-specific rotation modifier.
/// - `rotation(_ angle: Angle, anchor: UnitPoint = .center) -> RotatedShape<Self>`
@MainActor
enum RotationShapeModifier: RuntimeShapeModifier {
    case rotation(angle: Angle, anchor: UnitPoint)
    
    static let baseName: String = "rotation"
    
    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["anchor"],
            maxUnlabeled: 1,
            modifier: "RotationShapeModifier"
        )
        guard let first = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "RotationShapeModifier", argument: "angle")
        }
        guard let angle = Angle(syntax: first.expression), angle.degrees.isFinite else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "RotationShapeModifier",
                argument: "angle",
                reason: "angle must be a finite Angle"
            )
        }
        let anchor: UnitPoint = try syntax.parseDefaultArgument(
            named: "anchor",
            default: .center,
            modifier: "RotationShapeModifier"
        )
        self = .rotation(angle: angle, anchor: anchor)
    }
    
    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .rotation(let angle, let anchor):
            return .shape(AnyShape(content.rotation(angle, anchor: anchor)))
        }
    }
}

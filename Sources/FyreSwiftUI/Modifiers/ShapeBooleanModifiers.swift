//
//  ShapeBooleanModifiers.swift
//  FyreSwiftUI
//

import SwiftUI

/// Shape modifier for `union(_ other: T, eoFill: Bool)`
/// Returns a new shape with filled regions in either this shape or the given shape.
enum UnionShapeModifier: RuntimeShapeModifier {
    case union(AnyShape, eoFill: Bool)

    static let baseName = "union"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "UnionShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "UnionShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "UnionShapeModifier")
        self = .union(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .union(let other, let eoFill):
            return .shape(AnyShape(content.union(other, eoFill: eoFill)))
        }
    }
}

/// Shape modifier for `intersection(_ other: T, eoFill: Bool)`
/// Returns a new shape with filled regions common to both shapes.
enum IntersectionShapeModifier: RuntimeShapeModifier {
    case intersection(AnyShape, eoFill: Bool)

    static let baseName = "intersection"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "IntersectionShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "IntersectionShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "IntersectionShapeModifier")
        self = .intersection(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .intersection(let other, let eoFill):
            return .shape(AnyShape(content.intersection(other, eoFill: eoFill)))
        }
    }
}

/// Shape modifier for `subtracting(_ other: T, eoFill: Bool)`
/// Returns a new shape with filled regions from this shape that are not in the given shape.
enum SubtractingShapeModifier: RuntimeShapeModifier {
    case subtracting(AnyShape, eoFill: Bool)

    static let baseName = "subtracting"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "SubtractingShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SubtractingShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "SubtractingShapeModifier")
        self = .subtracting(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .subtracting(let other, let eoFill):
            return .shape(AnyShape(content.subtracting(other, eoFill: eoFill)))
        }
    }
}

/// Shape modifier for `symmetricDifference(_ other: T, eoFill: Bool)`
/// Returns a new shape with filled regions either from this shape or the given shape, but not in both.
enum SymmetricDifferenceShapeModifier: RuntimeShapeModifier {
    case symmetricDifference(AnyShape, eoFill: Bool)

    static let baseName = "symmetricDifference"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "SymmetricDifferenceShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SymmetricDifferenceShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "SymmetricDifferenceShapeModifier")
        self = .symmetricDifference(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .symmetricDifference(let other, let eoFill):
            return .shape(AnyShape(content.symmetricDifference(other, eoFill: eoFill)))
        }
    }
}

/// Shape modifier for `lineIntersection(_ other: T, eoFill: Bool)`
/// Returns a new shape with a line from this shape that overlaps the filled regions of the given shape.
enum LineIntersectionShapeModifier: RuntimeShapeModifier {
    case lineIntersection(AnyShape, eoFill: Bool)

    static let baseName = "lineIntersection"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "LineIntersectionShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "LineIntersectionShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "LineIntersectionShapeModifier")
        self = .lineIntersection(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .lineIntersection(let other, let eoFill):
            return .shape(AnyShape(content.lineIntersection(other, eoFill: eoFill)))
        }
    }
}

/// Shape modifier for `lineSubtraction(_ other: T, eoFill: Bool)`
/// Returns a new shape with a line from this shape that does not overlap the filled region of the given shape.
enum LineSubtractionShapeModifier: RuntimeShapeModifier {
    case lineSubtraction(AnyShape, eoFill: Bool)

    static let baseName = "lineSubtraction"

    init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["eoFill"], maxUnlabeled: 1, modifier: "LineSubtractionShapeModifier")
        guard let shapeArg = syntax.unlabeledArgument(at: 0),
              let shape = AnyShape(syntax: shapeArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "LineSubtractionShapeModifier", argument: "shape")
        }
        let eoFill: Bool = try syntax.parseDefaultArgument(named: "eoFill", default: false, modifier: "LineSubtractionShapeModifier")
        self = .lineSubtraction(shape, eoFill: eoFill)
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .lineSubtraction(let other, let eoFill):
            return .shape(AnyShape(content.lineSubtraction(other, eoFill: eoFill)))
        }
    }
}

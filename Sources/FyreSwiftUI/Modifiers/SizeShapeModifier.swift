//
//  SizeShapeModifier.swift
//  FyreSwiftUI
//

import SwiftUI
import SwiftSyntax

/// Shape-specific size modifier.
/// - `size(_ size: CGSize) -> some Shape`
/// - `size(width: CGFloat, height: CGFloat) -> some Shape`
/// - `size(_ size: CGSize, anchor: UnitPoint) -> some Shape`
/// - `size(width: CGFloat, height: CGFloat, anchor: UnitPoint) -> some Shape`
@MainActor
enum SizeShapeModifier: RuntimeShapeModifier {
    case size(CGSize)
    case sizeWithAnchor(CGSize, anchor: UnitPoint)
    case widthHeight(width: CGFloat, height: CGFloat)
    case widthHeightAnchor(width: CGFloat, height: CGFloat, anchor: UnitPoint)

    static let baseName: String = "size"

    init(syntax: FunctionCallExprSyntax) throws {
        let args = syntax.arguments

        let hasWidth = args.contains { $0.label?.text == "width" }
        let hasHeight = args.contains { $0.label?.text == "height" }
        let hasAnchor = args.contains { $0.label?.text == "anchor" }

        if hasWidth || hasHeight {
            try syntax.validateArguments(allowedLabels: ["width", "height", "anchor"], maxUnlabeled: 0, modifier: "SizeShapeModifier")
            guard let width = syntax.argument(named: "width").flatMap({ CGFloat(syntax: $0.expression) }),
                  let height = syntax.argument(named: "height").flatMap({ CGFloat(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "SizeShapeModifier", argument: "width and height")
            }
            guard width.isFinite, width >= 0, height.isFinite, height >= 0 else {
                throw ModifierParseError.invalidArgumentValue(modifier: "SizeShapeModifier", argument: "width/height", reason: "width and height must be finite and >= 0")
            }

            if hasAnchor {
                let anchor: UnitPoint = try syntax.parseDefaultArgument(named: "anchor", default: .center, modifier: "SizeShapeModifier")
                self = .widthHeightAnchor(width: width, height: height, anchor: anchor)
            } else {
                self = .widthHeight(width: width, height: height)
            }
        } else if let first = syntax.unlabeledArgument(at: 0) {
            try syntax.validateArguments(allowedLabels: ["anchor"], maxUnlabeled: 1, modifier: "SizeShapeModifier")
            guard let size = CGSize(syntax: first.expression),
                  size.width.isFinite, size.width >= 0,
                  size.height.isFinite, size.height >= 0 else {
                throw ModifierParseError.invalidArguments(modifier: "SizeShapeModifier", variant: "size(_:)", expectedTypes: "finite non-negative CGSize")
            }
            if hasAnchor {
                let anchor: UnitPoint = try syntax.parseDefaultArgument(named: "anchor", default: .center, modifier: "SizeShapeModifier")
                self = .sizeWithAnchor(size, anchor: anchor)
            } else {
                self = .size(size)
            }
        } else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SizeShapeModifier", argument: "size or width/height")
        }
    }

    func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .size(let size):
            return .shape(AnyShape(content.size(size)))
        case .sizeWithAnchor(let size, let anchor):
            return .shape(AnyShape(content.size(size, anchor: anchor)))
        case .widthHeight(let width, let height):
            return .shape(AnyShape(content.size(width: width, height: height)))
        case .widthHeightAnchor(let width, let height, let anchor):
            return .shape(AnyShape(content.size(width: width, height: height, anchor: anchor)))
        }
    }
}

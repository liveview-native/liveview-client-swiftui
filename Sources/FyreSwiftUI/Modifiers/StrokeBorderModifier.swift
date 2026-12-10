import SwiftUI
import SwiftSyntax

/// Shape-specific modifier for strokeBorder().
/// Uses true `.strokeBorder(...)` when applied to an `InsettableShape`, falling back to `.stroke(...)` otherwise.
public enum StrokeBorderModifier: @unchecked Sendable {
    case strokeBorderWithStyle(AnyShapeStyle, style: SwiftUICore.StrokeStyle, antialiased: Swift.Bool)
    case strokeBorderWithLineWidth(AnyShapeStyle, lineWidth: CoreFoundation.CGFloat, antialiased: Swift.Bool)
}

extension StrokeBorderModifier: RuntimeShapeModifier {
    public static var baseName: String { "strokeBorder" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        // Try style variant first
        do {
            try syntax.validateArguments(allowedLabels: ["style", "antialiased"], maxUnlabeled: 1, modifier: "StrokeBorderModifier")
            let value0: AnyShapeStyle = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "content", default: AnyShapeStyle(.foreground), modifier: "StrokeBorderModifier")
            guard let style = syntax.argument(named: "style").flatMap({ SwiftUICore.StrokeStyle(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "StrokeBorderModifier", argument: "style")
            }
            let antialiased: Swift.Bool = try syntax.parseDefaultArgument(named: "antialiased", default: true, modifier: "StrokeBorderModifier")
            self = .strokeBorderWithStyle(value0, style: style, antialiased: antialiased)
            return
        } catch {
            errors.append(error)
        }

        // Try lineWidth variant
        do {
            try syntax.validateArguments(allowedLabels: ["lineWidth", "antialiased"], maxUnlabeled: 1, modifier: "StrokeBorderModifier")
            let value0: AnyShapeStyle = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "content", default: AnyShapeStyle(.foreground), modifier: "StrokeBorderModifier")
            let lineWidth: CoreFoundation.CGFloat = try syntax.parseDefaultArgument(named: "lineWidth", default: 1, modifier: "StrokeBorderModifier")
            guard lineWidth.isFinite, lineWidth >= 0 else {
                throw ModifierParseError.invalidArgumentValue(modifier: "StrokeBorderModifier", argument: "lineWidth", reason: "lineWidth must be finite and >= 0")
            }
            let antialiased: Swift.Bool = try syntax.parseDefaultArgument(named: "antialiased", default: true, modifier: "StrokeBorderModifier")
            self = .strokeBorderWithLineWidth(value0, lineWidth: lineWidth, antialiased: antialiased)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "StrokeBorderModifier", errors: errors)
    }

    public func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        if let insettable = content as? any SwiftUI.InsettableShape {
            return .view(Self.applyStrokeBorder(to: insettable, modifier: self))
        }
        switch self {
        case .strokeBorderWithStyle(let shapeStyle, style: let style, antialiased: let antialiased):
            return .view(AnyView(content.stroke(shapeStyle, style: style, antialiased: antialiased)))
        case .strokeBorderWithLineWidth(let shapeStyle, lineWidth: let lineWidth, antialiased: let antialiased):
            let safeWidth = lineWidth.isFinite ? Swift.max(0, lineWidth) : 1
            return .view(AnyView(content.stroke(shapeStyle, lineWidth: safeWidth, antialiased: antialiased)))
        }
    }

    private static func applyStrokeBorder<IS: SwiftUI.InsettableShape>(
        to shape: IS,
        modifier: StrokeBorderModifier
    ) -> AnyView {
        switch modifier {
        case .strokeBorderWithStyle(let shapeStyle, style: let style, antialiased: let antialiased):
            return AnyView(shape.strokeBorder(shapeStyle, style: style, antialiased: antialiased))
        case .strokeBorderWithLineWidth(let shapeStyle, lineWidth: let lineWidth, antialiased: let antialiased):
            let safeWidth = lineWidth.isFinite ? Swift.max(0, lineWidth) : 1
            return AnyView(shape.strokeBorder(shapeStyle, lineWidth: safeWidth, antialiased: antialiased))
        }
    }
}

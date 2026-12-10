import SwiftUI
import SwiftSyntax

/// Shape-specific modifier for stroke().
/// This modifier only works on Shape types, not generic Views.
public enum StrokeModifier: @unchecked Sendable {
    case strokeWithStyle(AnyShapeStyle, style: SwiftUICore.StrokeStyle, antialiased: Swift.Bool)
    case strokeWithLineWidth(AnyShapeStyle, lineWidth: CoreFoundation.CGFloat, antialiased: Swift.Bool)
}

extension StrokeModifier: RuntimeShapeModifier {
    public static var baseName: String { "stroke" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        // Try style variant first
        do {
            try syntax.validateArguments(allowedLabels: ["style", "antialiased"], maxUnlabeled: 1, modifier: "StrokeModifier")
            let value0: AnyShapeStyle = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "content", default: AnyShapeStyle(.foreground), modifier: "StrokeModifier")
            guard let style = syntax.argument(named: "style").flatMap({ SwiftUICore.StrokeStyle(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "StrokeModifier", argument: "style")
            }
            let antialiased: Swift.Bool = try syntax.parseDefaultArgument(named: "antialiased", default: true, modifier: "StrokeModifier")
            self = .strokeWithStyle(value0, style: style, antialiased: antialiased)
            return
        } catch {
            errors.append(error)
        }

        // Try lineWidth variant
        do {
            try syntax.validateArguments(allowedLabels: ["lineWidth", "antialiased"], maxUnlabeled: 1, modifier: "StrokeModifier")
            let value0: AnyShapeStyle = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "content", default: AnyShapeStyle(.foreground), modifier: "StrokeModifier")
            let lineWidth: CoreFoundation.CGFloat = try syntax.parseDefaultArgument(named: "lineWidth", default: 1, modifier: "StrokeModifier")
            guard lineWidth.isFinite, lineWidth >= 0 else {
                throw ModifierParseError.invalidArgumentValue(modifier: "StrokeModifier", argument: "lineWidth", reason: "lineWidth must be finite and >= 0")
            }
            let antialiased: Swift.Bool = try syntax.parseDefaultArgument(named: "antialiased", default: true, modifier: "StrokeModifier")
            self = .strokeWithLineWidth(value0, lineWidth: lineWidth, antialiased: antialiased)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "StrokeModifier", errors: errors)
    }

    public func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .strokeWithStyle(let shapeStyle, style: let style, antialiased: let antialiased):
            return .view(AnyView(content.stroke(shapeStyle, style: style, antialiased: antialiased)))
        case .strokeWithLineWidth(let shapeStyle, lineWidth: let lineWidth, antialiased: let antialiased):
            let safeWidth = lineWidth.isFinite ? Swift.max(0, lineWidth) : 1
            return .view(AnyView(content.stroke(shapeStyle, lineWidth: safeWidth, antialiased: antialiased)))
        }
    }
}

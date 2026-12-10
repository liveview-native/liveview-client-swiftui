import SwiftUI

/// Shape-specific modifier for fill().
/// This modifier only works on Shape types, not generic Views.
public enum FillModifier: @unchecked Sendable {
    case fill(AnyShapeStyle, style: SwiftUICore.FillStyle)
}

extension FillModifier: RuntimeShapeModifier {
    public static var baseName: String { "fill" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["style"], maxUnlabeled: 1, modifier: "FillModifier")
        let value0: AnyShapeStyle = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "content", default: AnyShapeStyle(.foreground), modifier: "FillModifier")
        let style: SwiftUICore.FillStyle = try syntax.parseDefaultArgument(named: "style", default: FillStyle(), modifier: "FillModifier")
        self = .fill(value0, style: style)
    }

    public func shapeBody<S: SwiftUI.Shape>(content: S) -> ShapeModifierResult {
        switch self {
        case .fill(let shapeStyle, style: let style):
            return .view(AnyView(content.fill(shapeStyle, style: style)))
        }
    }
}
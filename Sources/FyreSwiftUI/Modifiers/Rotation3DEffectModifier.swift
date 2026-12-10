import SwiftUI
import SwiftSyntax

/// Modifier for applying 3D rotation effects to views.
///
/// Usage:
/// ```html
/// <vstack modifiers="rotation3DEffect(.degrees(45), axis: (x: 1, y: 0, z: 0))">
/// <vstack modifiers="rotation3DEffect(.radians(0.5), axis: (x: 0, y: 1, z: 0), anchor: .center)">
/// <vstack modifiers="rotation3DEffect(.degrees(30), axis: (x: 1, y: 1, z: 0), perspective: 0.5)">
/// ```
public enum Rotation3DEffectModifier: @unchecked Sendable {
    case rotation3DEffect(SwiftUICore.Angle, axis: (x: CoreFoundation.CGFloat, y: CoreFoundation.CGFloat, z: CoreFoundation.CGFloat), anchor: SwiftUICore.UnitPoint, anchorZ: CoreFoundation.CGFloat, perspective: CoreFoundation.CGFloat)
}

extension Rotation3DEffectModifier: RuntimeViewModifier {
    public static var baseName: String { "rotation3DEffect" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            try syntax.validateArguments(
                allowedLabels: ["axis", "anchor", "anchorZ", "perspective"],
                maxUnlabeled: 1,
                modifier: "Rotation3DEffectModifier"
            )
            guard let value0 = syntax.unlabeledArgument(at: 0).flatMap({ SwiftUICore.Angle(syntax: $0.expression) }),
                  value0.degrees.isFinite else {
                throw ModifierParseError.missingRequiredArgument(modifier: "Rotation3DEffectModifier", argument: "angle")
            }
            guard let axis = syntax.argument(named: "axis").flatMap({ Self.parseAxisTuple(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "Rotation3DEffectModifier", argument: "axis")
            }
            let anchor: SwiftUICore.UnitPoint = try syntax.parseDefaultArgument(named: "anchor", default: .center, modifier: "Rotation3DEffectModifier")
            let anchorZ: CoreFoundation.CGFloat = try syntax.parseDefaultArgument(named: "anchorZ", default: 0, modifier: "Rotation3DEffectModifier")
            let perspective: CoreFoundation.CGFloat = try syntax.parseDefaultArgument(named: "perspective", default: 1, modifier: "Rotation3DEffectModifier")
            guard anchorZ.isFinite else {
                throw ModifierParseError.invalidArgumentValue(modifier: "Rotation3DEffectModifier", argument: "anchorZ", reason: "anchorZ must be finite")
            }
            guard perspective.isFinite else {
                throw ModifierParseError.invalidArgumentValue(modifier: "Rotation3DEffectModifier", argument: "perspective", reason: "perspective must be finite")
            }
            self = .rotation3DEffect(value0, axis: axis, anchor: anchor, anchorZ: anchorZ, perspective: perspective)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "Rotation3DEffectModifier", errors: errors)
    }

    /// Parse a tuple expression like (x: 1, y: 0, z: 0) with finite entries.
    private static func parseAxisTuple(syntax: some SyntaxProtocol) -> (x: CGFloat, y: CGFloat, z: CGFloat)? {
        guard let tuple = syntax.as(TupleExprSyntax.self),
              tuple.elements.count == 3 else {
            return nil
        }

        var x: CGFloat?
        var y: CGFloat?
        var z: CGFloat?

        for element in tuple.elements {
            guard let label = element.label?.text else { return nil }
            switch label {
            case "x":
                guard let v = CGFloat(syntax: element.expression), v.isFinite else { return nil }
                x = v
            case "y":
                guard let v = CGFloat(syntax: element.expression), v.isFinite else { return nil }
                y = v
            case "z":
                guard let v = CGFloat(syntax: element.expression), v.isFinite else { return nil }
                z = v
            default:
                return nil
            }
        }

        if let x, let y, let z {
            return (x: x, y: y, z: z)
        }
        return nil
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .rotation3DEffect(let value0, axis: let axis, anchor: let anchor, anchorZ: let anchorZ, perspective: let perspective):
            _content.rotation3DEffect(value0, axis: axis, anchor: anchor, anchorZ: anchorZ, perspective: perspective)
        }
    }
}

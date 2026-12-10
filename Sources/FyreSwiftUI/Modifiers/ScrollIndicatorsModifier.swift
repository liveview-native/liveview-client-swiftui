import SwiftUI

/// Modifier for controlling scroll indicator visibility.
/// Usage: `.scrollIndicators(.hidden)` or `.scrollIndicators(.visible, axes: [.horizontal, .vertical])`
@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
public enum ScrollIndicatorsModifier: @unchecked Sendable {
    case scrollIndicators(ScrollIndicatorVisibility, axes: Axis.Set)
}

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension ScrollIndicatorsModifier: RuntimeViewModifier {
    public static var baseName: String { "scrollIndicators" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["axes"],
            maxUnlabeled: 1,
            modifier: "ScrollIndicatorsModifier"
        )
        guard let visibilityArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ScrollIndicatorsModifier", argument: "visibility")
        }
        guard let visibility = ScrollIndicatorVisibility(syntax: visibilityArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "ScrollIndicatorsModifier",
                argument: "visibility",
                reason: "could not parse '\(visibilityArg.expression.boundedDescription())' as ScrollIndicatorVisibility"
            )
        }

        let axes: Axis.Set
        if let axesArg = syntax.argument(named: "axes") {
            axes = try Self.parseAxisSet(axesArg.expression)
        } else {
            axes = [.vertical, .horizontal]
        }

        self = .scrollIndicators(visibility, axes: axes)
    }

    private static func parseAxisSet(_ expr: ModifierExpr) throws -> Axis.Set {
        if case .array(let elements) = expr {
            var result: Axis.Set = []
            for element in elements {
                // Disallow nested arrays in OptionSet literals.
                if case .array = element {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "ScrollIndicatorsModifier",
                        argument: "axes",
                        reason: "nested arrays are not valid Axis.Set literals"
                    )
                }
                guard let single = Self.parseSingleAxis(element) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "ScrollIndicatorsModifier",
                        argument: "axes",
                        reason: "could not parse '\(element.boundedDescription())' as Axis.Set"
                    )
                }
                result.formUnion(single)
            }
            return result
        }

        if let single = Self.parseSingleAxis(expr) {
            return single
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "ScrollIndicatorsModifier",
            argument: "axes",
            reason: "could not parse '\(expr.boundedDescription())' as Axis.Set"
        )
    }

    private static func parseSingleAxis(_ expr: ModifierExpr) -> Axis.Set? {
        guard let name = expr.memberName(allowingBases: ["Axis.Set", "Axis"]) else {
            return nil
        }
        switch name {
        case "vertical":
            return .vertical
        case "horizontal":
            return .horizontal
        default:
            return nil
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .scrollIndicators(let visibility, let axes):
            _content.scrollIndicators(visibility, axes: axes)
        }
    }
}
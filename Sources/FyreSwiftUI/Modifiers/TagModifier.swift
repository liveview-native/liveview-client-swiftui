import SwiftUI
/// Generated modifier enum for TagModifier modifiers.
/// Unboxes concrete `String`, `Int`, `Double`, and `Bool` tags from `AnyHashable` so
/// `List`, `Picker`, and `TabView` selection bindings match accurately.
public enum TagModifier: @unchecked Sendable {
    case tag(AnyHashable, includeOptional: Swift.Bool)
}

extension TagModifier: RuntimeViewModifier {
    public static var baseName: String { "tag" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["includeOptional"], maxUnlabeled: 1, modifier: "TagModifier")
        guard let tagArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "TagModifier", argument: "tag")
        }

        let value0: AnyHashable
        if let boolValue = Swift.Bool(syntax: tagArg.expression) {
            value0 = AnyHashable(boolValue)
        } else if let parsed = AnyHashable(syntax: tagArg.expression) {
            if let doubleValue = parsed.base as? Swift.Double, !doubleValue.isFinite {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "TagModifier",
                    argument: "tag",
                    reason: "tag Double value must be finite"
                )
            }
            value0 = parsed
        } else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "TagModifier",
                argument: "tag",
                reason: "could not parse '\(tagArg.expression.boundedDescription())' as a hashable tag value"
            )
        }

        let includeOptional: Swift.Bool = try syntax.parseDefaultArgument(
            named: "includeOptional",
            default: true,
            modifier: "TagModifier"
        )
        self = .tag(value0, includeOptional: includeOptional)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .tag(let value0, includeOptional: let includeOptional):
            if let s = value0.base as? String {
                _content.tag(s, includeOptional: includeOptional)
            } else if let i = value0.base as? Int {
                _content.tag(i, includeOptional: includeOptional)
            } else if let d = value0.base as? Double {
                _content.tag(d, includeOptional: includeOptional)
            } else if let b = value0.base as? Bool {
                _content.tag(b, includeOptional: includeOptional)
            } else {
                _content.tag(value0, includeOptional: includeOptional)
            }
        }
    }
}

import SwiftUI
import SwiftSyntax

/// Generated modifier enum for TagModifier modifiers.
/// Unboxes concrete `String`, `Int`, and `Double` tags from `AnyHashable` so
/// `List`, `Picker`, and `TabView` selection bindings match accurately.
public enum TagModifier: @unchecked Sendable {
    case tag(AnyHashable, includeOptional: Swift.Bool)
}

extension TagModifier: RuntimeViewModifier {
    public static var baseName: String { "tag" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            try syntax.validateArguments(allowedLabels: ["includeOptional"], maxUnlabeled: 1, modifier: "TagModifier")
            guard let value0 = syntax.unlabeledArgument(at: 0).flatMap({ AnyHashable(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "TagModifier", argument: "tag")
            }
            let includeOptional: Swift.Bool = try syntax.parseDefaultArgument(named: "includeOptional", default: true, modifier: "TagModifier")
            self = .tag(value0, includeOptional: includeOptional)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "TagModifier", errors: errors)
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
            } else {
                _content.tag(value0, includeOptional: includeOptional)
            }
        }
    }
}

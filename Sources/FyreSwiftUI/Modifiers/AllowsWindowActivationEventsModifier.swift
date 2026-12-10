import SwiftUI
import SwiftSyntax

#if os(macOS)
/// Modifier for `allowsWindowActivationEvents` (macOS only).
public enum AllowsWindowActivationEventsModifier: @unchecked Sendable {
    case allowsWindowActivationEventsWithSwiftBoolOptional(Swift.Bool?)
    case allowsWindowActivationEvents
}

extension AllowsWindowActivationEventsModifier: RuntimeViewModifier {
    public static var baseName: String { "allowsWindowActivationEvents" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            guard syntax.arguments.isEmpty else {
                throw ModifierParseError.unexpectedArgumentCount(
                    modifier: "AllowsWindowActivationEventsModifier",
                    expected: [0],
                    found: syntax.arguments.count
                )
            }
            self = .allowsWindowActivationEvents
            return
        } catch {
            errors.append(error)
        }
        do {
            try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AllowsWindowActivationEventsModifier")
            guard syntax.arguments.count == 1 else {
                throw ModifierParseError.unexpectedArgumentCount(
                    modifier: "AllowsWindowActivationEventsModifier",
                    expected: [1],
                    found: syntax.arguments.count
                )
            }
            let value0: Swift.Bool? = try syntax.parseOptionalUnlabeledArgument(at: 0, name: "value", modifier: "AllowsWindowActivationEventsModifier")
            self = .allowsWindowActivationEventsWithSwiftBoolOptional(value0)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "AllowsWindowActivationEventsModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .allowsWindowActivationEventsWithSwiftBoolOptional(let value0):
            _content.allowsWindowActivationEvents(value0)
        case .allowsWindowActivationEvents:
            _content.allowsWindowActivationEvents()
        }
    }
}
#endif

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
            let value0: Swift.Bool? = (syntax.arguments.count > 0 ? syntax.arguments[0] : nil).flatMap({ Swift.Bool(syntax: $0.expression) }) ?? nil
            self = .allowsWindowActivationEventsWithSwiftBoolOptional(value0)
            return
        } catch {
            errors.append(error)
        }
        do {
            self = .allowsWindowActivationEvents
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

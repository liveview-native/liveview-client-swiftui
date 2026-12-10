import SwiftUI
import SwiftSyntax

/// Modifier for `tabViewBottomAccessory` (iOS 26.0+).
#if os(iOS)
public enum TabViewBottomAccessoryModifier: @unchecked Sendable {
    case tabViewBottomAccessory(content: ViewReference)
}

extension TabViewBottomAccessoryModifier: RuntimeViewModifier {
    public static var baseName: String { "tabViewBottomAccessory" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "TabViewBottomAccessoryModifier", argument: "content")
            }
            self = .tabViewBottomAccessory(content: content)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "TabViewBottomAccessoryModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .tabViewBottomAccessory(content: let content):
            if #available(iOS 26.0, *) {
                _content.tabViewBottomAccessory(content: { content })
            } else {
                _content
            }
        }
    }
}
#endif

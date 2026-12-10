import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for adding an accessibility scroll action to the view.
public enum AccessibilityScrollActionModifier: @unchecked Sendable {
    case accessibilityScrollAction(String)
}

extension AccessibilityScrollActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityScrollAction" }

    public init(syntax: FunctionCallExprSyntax) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AccessibilityScrollActionModifier")
        let handler: String
        if let arg = syntax.unlabeledArgument(at: 0) {
            guard let name = arg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "AccessibilityScrollActionModifier",
                    argument: "handler",
                    reason: "could not parse '\(arg.expression.trimmedDescription)' as event handler name"
                )
            }
            handler = name
        } else {
            handler = "accessibilityScroll"
        }
        self = .accessibilityScrollAction(handler)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .accessibilityScrollAction(let handler):
            AccessibilityScrollActionBody(content: _content, eventName: handler)
        }
    }
}

private struct AccessibilityScrollActionBody<Content: View>: View {
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    let content: Content
    let eventName: String

    var body: some View {
        content.accessibilityScrollAction { edge in
            guard let node, let session else { return }
            let edgeValue: String
            switch edge {
            case .top:
                edgeValue = "top"
            case .bottom:
                edgeValue = "bottom"
            case .leading:
                edgeValue = "leading"
            case .trailing:
                edgeValue = "trailing"
            }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detailJSON: "\"\(edgeValue)\""
            )
        }
    }
}

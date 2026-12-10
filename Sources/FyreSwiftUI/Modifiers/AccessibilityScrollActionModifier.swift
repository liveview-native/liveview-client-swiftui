import SwiftUI
import FyreBridge

/// Modifier for adding an accessibility scroll action to the view.
public enum AccessibilityScrollActionModifier: @unchecked Sendable {
    case accessibilityScrollAction(String)
}

extension AccessibilityScrollActionModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityScrollAction" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "AccessibilityScrollActionModifier")
        let handler: String
        if let arg = syntax.unlabeledArgument(at: 0) {
            guard let name = arg.expression.identifierName else {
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    let content: Content
    let eventName: String

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        content.accessibilityScrollAction { edge in
            guard !effectiveFrozen, let activeNode, let activeSession else { return }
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
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detailJSON: "\"\(edgeValue)\""
            )
        }
    }
}

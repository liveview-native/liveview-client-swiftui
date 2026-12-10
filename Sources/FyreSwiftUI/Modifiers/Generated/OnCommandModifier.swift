#if os(macOS)
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling Objective-C selector commands (macOS only).
public enum OnCommandModifier: @unchecked Sendable {
    case onCommand(selector: ObjectiveC.Selector, perform: String)
}

extension OnCommandModifier: RuntimeViewModifier {
    public static var baseName: String { "onCommand" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let selectorArg = (syntax.arguments.count > 0 ? syntax.arguments[syntax.arguments.startIndex] : nil),
              let selectorName = String(syntax: selectorArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnCommandModifier", argument: "selector")
        }
        let selector = ObjectiveC.Selector(selectorName)
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "command"
        self = .onCommand(selector: selector, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onCommand(let selector, let perform):
            OnCommandModifierBody(selector: selector, eventName: perform, content: _content)
        }
    }
}

private struct OnCommandModifierBody<Content: View>: View {
    let selector: ObjectiveC.Selector
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onCommand(selector) {
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["selector": String(describing: selector)]
            )
        }
    }
}
#endif

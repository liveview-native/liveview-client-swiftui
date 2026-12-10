import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling attribute value changes.
public enum OnChangeModifier: @unchecked Sendable {
    case onChange(of: String, initial: Bool, perform: String)
}

extension OnChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let attributeName = syntax.argument(named: "of").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnChangeModifier", argument: "of")
        }

        let initial = syntax.argument(named: "initial").flatMap({ Bool(syntax: $0.expression) }) ?? false
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "\(attributeName)Changed"

        self = .onChange(of: attributeName, initial: initial, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onChange(let attributeName, let initial, let eventName):
            OnChangeModifierBody(attributeName: attributeName, initial: initial, eventName: eventName, content: _content)
        }
    }
}

private struct OnChangeModifierBody<Content: View>: View {
    let attributeName: String
    let initial: Bool
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var observedValue: String? {
        node?.attributeValue(for: attributeName)
    }

    var body: some View {
        content.onChange(of: observedValue, initial: initial) { oldValue, newValue in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "oldValue": oldValue ?? NSNull(),
                    "newValue": newValue ?? NSNull()
                ]
            )
        }
    }
}

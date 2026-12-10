import Foundation
import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling user activity continuation (Handoff, Spotlight, Universal Links).
public enum OnContinueUserActivityModifier: @unchecked Sendable {
    case onContinueUserActivity(activityType: String, perform: String)
}

extension OnContinueUserActivityModifier: RuntimeViewModifier {
    public static var baseName: String { "onContinueUserActivity" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let activityType = (syntax.arguments.count > 0 ? syntax.arguments[syntax.arguments.startIndex] : nil).flatMap({ String(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnContinueUserActivityModifier", argument: "activityType")
        }
        let perform = syntax.argument(named: "perform").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "continueUserActivity"
        self = .onContinueUserActivity(activityType: activityType, perform: perform)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onContinueUserActivity(let activityType, let perform):
            OnContinueUserActivityModifierBody(activityType: activityType, eventName: perform, content: _content)
        }
    }
}

private struct OnContinueUserActivityModifierBody<Content: View>: View {
    let activityType: String
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onContinueUserActivity(activityType) { activity in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: [
                    "activityType": activityType,
                    "webpageURL": activity.webpageURL?.absoluteString ?? NSNull(),
                    "title": activity.title ?? ""
                ]
            )
        }
    }
}

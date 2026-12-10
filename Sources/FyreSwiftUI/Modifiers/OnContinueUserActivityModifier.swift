import Foundation
import SwiftUI
import FyreBridge

/// Modifier for handling user activity continuation (Handoff, Spotlight, Universal Links).
public enum OnContinueUserActivityModifier: @unchecked Sendable {
    case onContinueUserActivity(activityType: String, perform: String)
}

extension OnContinueUserActivityModifier: RuntimeViewModifier {
    public static var baseName: String { "onContinueUserActivity" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["perform"],
            maxUnlabeled: 1,
            modifier: "OnContinueUserActivityModifier"
        )
        guard let activityArg = syntax.unlabeledArgument(at: 0),
              let activityType = String(syntax: activityArg.expression),
              !activityType.isEmpty else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnContinueUserActivityModifier", argument: "activityType")
        }
        let perform: String
        if let arg = syntax.argument(named: "perform") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnContinueUserActivityModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "continueUserActivity"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onContinueUserActivity(activityType) { activity in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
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

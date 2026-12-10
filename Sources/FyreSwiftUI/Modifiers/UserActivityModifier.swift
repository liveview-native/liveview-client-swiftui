import SwiftUI
import FyreBridge

/// Modifier for advertising a user activity type (Handoff, Siri, Spotlight).
public enum UserActivityModifier: @unchecked Sendable {
    case userActivity(activityType: String, isActive: Bool, update: String)
}

extension UserActivityModifier: RuntimeViewModifier {
    public static var baseName: String { "userActivity" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["isActive", "update"],
            maxUnlabeled: 1,
            modifier: "UserActivityModifier"
        )
        guard let activityArg = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "UserActivityModifier", argument: "activityType")
        }
        guard let activityType = String(syntax: activityArg.expression), !activityType.isEmpty else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "UserActivityModifier",
                argument: "activityType",
                reason: "expected a non-empty String literal"
            )
        }

        let isActive: Bool = try syntax.parseDefaultArgument(
            named: "isActive",
            default: true,
            modifier: "UserActivityModifier"
        )

        let update: String
        if let updateArg = syntax.argument(named: "update") {
            guard let name = updateArg.expression.identifierName ?? String(syntax: updateArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "UserActivityModifier",
                    argument: "update",
                    reason: "expected an event name identifier or string literal"
                )
            }
            update = name
        } else {
            update = "userActivity"
        }

        self = .userActivity(activityType: activityType, isActive: isActive, update: update)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .userActivity(let activityType, let isActive, let update):
            UserActivityModifierBody(
                activityType: activityType,
                isActive: isActive,
                eventName: update,
                content: _content
            )
        }
    }
}

private struct UserActivityModifierBody<Content: View>: View {
    let activityType: String
    let isActive: Bool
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

        content.userActivity(activityType, isActive: isActive && !frozen) { _ in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["activityType": activityType]
            )
        }
    }
}

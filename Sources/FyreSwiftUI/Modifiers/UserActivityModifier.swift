import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for advertising a user activity type (Handoff, Siri, Spotlight).
public enum UserActivityModifier: @unchecked Sendable {
    case userActivity(activityType: String, isActive: Bool, update: String)
}

extension UserActivityModifier: RuntimeViewModifier {
    public static var baseName: String { "userActivity" }

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let activityType = (syntax.arguments.first).flatMap({ String(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "UserActivityModifier", argument: "activityType")
        }

        let isActive = syntax.argument(named: "isActive").flatMap({ Bool(syntax: $0.expression) }) ?? true
        let update = syntax.argument(named: "update")
            .flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "userActivity"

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

    var body: some View {
        content.userActivity(activityType, isActive: isActive) { _ in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["activityType": activityType]
            )
        }
    }
}

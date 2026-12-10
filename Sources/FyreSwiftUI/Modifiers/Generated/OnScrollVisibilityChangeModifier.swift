import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for handling scroll visibility changes.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollVisibilityChangeModifier: @unchecked Sendable {
    case onScrollVisibilityChange(threshold: Double, action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollVisibilityChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollVisibilityChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let rawThreshold = syntax.argument(named: "threshold").flatMap({ Double(syntax: $0.expression) }) ?? 0.5
        let threshold = rawThreshold.isFinite ? min(1, max(0, rawThreshold)) : 0.5
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "scrollVisibilityChange"
        self = .onScrollVisibilityChange(threshold: threshold, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onScrollVisibilityChange(let threshold, let action):
            OnScrollVisibilityChangeModifierBody(
                threshold: threshold.isFinite ? min(1, max(0, threshold)) : 0.5,
                eventName: action,
                content: _content
            )
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct OnScrollVisibilityChangeModifierBody<Content: View>: View {
    let threshold: Double
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onScrollVisibilityChange(threshold: threshold) { isVisible in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["isVisible": isVisible]
            )
        }
    }
}

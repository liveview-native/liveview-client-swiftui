import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for observing scroll target visibility changes in `ScrollView`s.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollTargetVisibilityChangeModifier: @unchecked Sendable {
    case onScrollTargetVisibilityChange(threshold: Double, action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollTargetVisibilityChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollTargetVisibilityChange" }

    public init(syntax: FunctionCallExprSyntax) throws {
        let rawThreshold = syntax.argument(named: "threshold").flatMap({ Double(syntax: $0.expression) }) ?? 0.5
        let threshold = rawThreshold.isFinite ? min(1, max(0, rawThreshold)) : 0.5
        let action = syntax.argument(named: "action").flatMap({ $0.expression.as(DeclReferenceExprSyntax.self)?.baseName.text }) ?? "scrollTargetVisibilityChange"
        self = .onScrollTargetVisibilityChange(threshold: threshold, action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onScrollTargetVisibilityChange(let threshold, let action):
            OnScrollTargetVisibilityChangeModifierBody(
                threshold: threshold.isFinite ? min(1, max(0, threshold)) : 0.5,
                eventName: action,
                content: _content
            )
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct OnScrollTargetVisibilityChangeModifierBody<Content: View>: View {
    let threshold: Double
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        content.onScrollTargetVisibilityChange(idType: String.self, threshold: threshold) { visibleIds in
            guard let node, let session else { return }
            session.dispatchCustomEvent(
                node.id,
                name: eventName,
                detail: ["visibleIds": visibleIds]
            )
        }
    }
}

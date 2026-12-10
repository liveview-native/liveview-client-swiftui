import SwiftUI
import FyreBridge

/// Modifier for observing scroll target visibility changes in `ScrollView`s.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollTargetVisibilityChangeModifier: @unchecked Sendable {
    case onScrollTargetVisibilityChange(threshold: Double, action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollTargetVisibilityChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollTargetVisibilityChange" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["threshold", "action"],
            maxUnlabeled: 0,
            modifier: "OnScrollTargetVisibilityChangeModifier"
        )
        let threshold: Double
        if let thresholdArg = syntax.argument(named: "threshold") {
            guard let parsed = Double(finiteSyntax: thresholdArg.expression),
                  parsed >= 0, parsed <= 1 else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnScrollTargetVisibilityChangeModifier",
                    argument: "threshold",
                    reason: "threshold must be a finite Double in 0...1"
                )
            }
            threshold = parsed
        } else {
            threshold = 0.5
        }

        let action: String
        if let arg = syntax.argument(named: "action") {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnScrollTargetVisibilityChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "scrollTargetVisibilityChange"
        }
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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onScrollTargetVisibilityChange(idType: String.self, threshold: threshold) { visibleIds in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: ["visibleIds": visibleIds]
            )
        }
    }
}

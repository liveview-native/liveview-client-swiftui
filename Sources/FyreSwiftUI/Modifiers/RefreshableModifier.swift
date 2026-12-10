import SwiftUI
import FyreBridge

/// Modifier for adding pull-to-refresh functionality to scrollable views.
public enum RefreshableModifier: @unchecked Sendable {
    case refreshable(action: String)
}

extension RefreshableModifier: RuntimeViewModifier {
    public static var baseName: String { "refreshable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 0,
            modifier: "RefreshableModifier"
        )
        let action: String
        if let actionArg = syntax.argument(named: "action") {
            guard let name = actionArg.expression.identifierName ?? String(syntax: actionArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "RefreshableModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "refresh"
        }
        self = .refreshable(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .refreshable(let action):
            RefreshableModifierBody(eventName: action, content: _content)
        }
    }
}

private struct RefreshableModifierBody<Content: View>: View {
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

        content.refreshable {
            guard !frozen, let activeNode, let activeSession else { return }
            let initialSequence = activeSession.store.lastSequence
            activeSession.dispatchCustomEvent(activeNode.id, name: eventName, detailJSON: "{}")
            await Self.awaitRefreshSettlement(
                session: activeSession,
                initialSequence: initialSequence
            )
        }
    }

    /// Holds the pull-to-refresh indicator long enough for the engine commit to settle
    /// (or until a bounded ceiling) without dismissing instantaneously, while cancelling
    /// immediately if the view disappears.
    @MainActor
    private static func awaitRefreshSettlement(
        session: FyreTabSession,
        initialSequence: UInt64
    ) async {
        let clock = ContinuousClock()
        let minSettleDeadline = clock.now.advanced(by: .milliseconds(150))
        let maxWaitDeadline = clock.now.advanced(by: .milliseconds(1_500))

        while !Task.isCancelled {
            let sequenceAdvanced = session.store.lastSequence != initialSequence
            let now = clock.now
            if sequenceAdvanced && now >= minSettleDeadline {
                return
            }
            if now >= maxWaitDeadline {
                return
            }
            let step: Duration = sequenceAdvanced
                ? min(Duration.milliseconds(50), now.duration(to: minSettleDeadline))
                : .milliseconds(30)
            do {
                try await Task.sleep(for: max(Duration.milliseconds(1), step))
            } catch {
                return
            }
        }
    }
}

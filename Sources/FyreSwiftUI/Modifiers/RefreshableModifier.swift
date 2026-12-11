import Observation
import SwiftUI
import Synchronization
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

private final class RefreshWaitSignal: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Void, Never>?
        var signaled = false
    }

    private let state = Mutex(State())

    func install(_ continuation: CheckedContinuation<Void, Never>) {
        let shouldResumeImmediately: Bool = state.withLock { state in
            if state.signaled {
                return true
            }
            state.continuation = continuation
            return false
        }
        if shouldResumeImmediately {
            continuation.resume()
        }
    }

    func signal() {
        let continuation: CheckedContinuation<Void, Never>? = state.withLock { state in
            if state.signaled { return nil }
            state.signaled = true
            let cont = state.continuation
            state.continuation = nil
            return cont
        }
        continuation?.resume()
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
            await RefreshableModifier.awaitRefreshSettlement(
                session: activeSession,
                initialSequence: initialSequence
            )
        }
    }
}

extension RefreshableModifier {
    /// Suspends event-driven via `withObservationTracking` until the next engine commit
    /// advances `session.store.lastSequence`, or until `timeout` elapses / view cancels.
    @MainActor
    static func awaitRefreshSettlement(
        session: FyreTabSession,
        initialSequence: UInt64,
        timeout: Duration = .milliseconds(1_500)
    ) async {
        guard !Task.isCancelled else { return }

        let signal = RefreshWaitSignal()
        let observed = withObservationTracking {
            session.store.lastSequence
        } onChange: {
            signal.signal()
        }
        if observed != initialSequence {
            return
        }

        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            signal.signal()
        }
        defer { timeoutTask.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                signal.install(continuation)
            }
        } onCancel: {
            signal.signal()
        }
    }
}

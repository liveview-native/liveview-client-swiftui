import SwiftUI
import FyreBridge

/// Modifier for handling scroll phase changes on scroll views.
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
public enum OnScrollPhaseChangeModifier: @unchecked Sendable {
    case onScrollPhaseChange(action: String)
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension OnScrollPhaseChangeModifier: RuntimeViewModifier {
    public static var baseName: String { "onScrollPhaseChange" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["action"],
            maxUnlabeled: 1,
            modifier: "OnScrollPhaseChangeModifier"
        )
        let namedArg = syntax.argument(named: "action")
        let unlabeledArg = syntax.unlabeledArgument(at: 0)
        if namedArg != nil && unlabeledArg != nil {
            throw ModifierParseError.unexpectedArgumentCount(
                modifier: "OnScrollPhaseChangeModifier",
                expected: [0, 1],
                found: syntax.arguments.count
            )
        }
        let action: String
        if let arg = namedArg ?? unlabeledArg {
            guard let name = arg.expression.identifierName ?? String(syntax: arg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnScrollPhaseChangeModifier",
                    argument: "action",
                    reason: "expected an event name identifier or string literal"
                )
            }
            action = name
        } else {
            action = "scrollPhaseChange"
        }
        self = .onScrollPhaseChange(action: action)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onScrollPhaseChange(let action):
            OnScrollPhaseChangeModifierBody(eventName: action, content: _content)
        }
    }
}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
private struct OnScrollPhaseChangeModifierBody<Content: View>: View {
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

        content.onScrollPhaseChange { oldPhase, newPhase in
            guard !frozen, let activeNode, let activeSession else { return }
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: eventName,
                detail: [
                    "oldPhase": scrollPhaseName(oldPhase),
                    "newPhase": scrollPhaseName(newPhase)
                ]
            )
        }
    }

    private func scrollPhaseName(_ phase: ScrollPhase) -> String {
        switch phase {
        case .idle: return "idle"
        case .tracking: return "tracking"
        case .interacting: return "interacting"
        case .decelerating: return "decelerating"
        case .animating: return "animating"
        @unknown default: return "unknown"
        }
    }
}
#endif

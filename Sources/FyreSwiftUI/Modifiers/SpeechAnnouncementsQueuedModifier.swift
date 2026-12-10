import SwiftUI
/// Modifier for configuring VoiceOver to queue announcements.
///
/// Usage:
/// ```html
/// <text modifiers="speechAnnouncementsQueued()">Queued</text>
/// <text modifiers="speechAnnouncementsQueued(true)">Queued</text>
/// <text modifiers="speechAnnouncementsQueued(false)">Not Queued</text>
/// ```
public enum SpeechAnnouncementsQueuedModifier: @unchecked Sendable {
    case speechAnnouncementsQueued(Bool)
}

extension SpeechAnnouncementsQueuedModifier: RuntimeViewModifier {
    public static var baseName: String { "speechAnnouncementsQueued" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "SpeechAnnouncementsQueuedModifier"
        )
        let value: Bool = try syntax.parseDefaultUnlabeledArgument(
            at: 0,
            name: "value",
            default: true,
            modifier: "SpeechAnnouncementsQueuedModifier"
        )
        self = .speechAnnouncementsQueued(value)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .speechAnnouncementsQueued(let value):
            _content.speechAnnouncementsQueued(value)
        }
    }
}

import SwiftUI
import FyreBridge

/// Modifier for attaching high-priority gestures to views.
/// High-priority gestures take precedence over gestures defined by the containing view.
/// Gesture callbacks dispatch events to JavaScript.
///
/// Usage:
/// ```html
/// <!-- High-priority drag gesture -->
/// <vstack modifiers="highPriorityGesture(DragGesture().onChanged(dragging).onEnded(dragEnd))">
///
/// <!-- High-priority tap gesture -->
/// <vstack modifiers="highPriorityGesture(TapGesture().onEnded(tapped))">
///
/// <!-- With gesture mask -->
/// <vstack modifiers="highPriorityGesture(TapGesture().onEnded(tapped), including: .gesture)">
///
/// <!-- With isEnabled control -->
/// <vstack modifiers="highPriorityGesture(TapGesture().onEnded(tapped), isEnabled: false)">
/// ```
///
/// JavaScript:
/// ```javascript
/// element.addEventListener("dragging", (e) => {
///     console.log("Drag location:", e.detail.location);
/// });
/// ```
public enum HighPriorityGestureModifier: @unchecked Sendable {
    case highPriorityGesture(ParsedGesture, including: GestureMask, isEnabled: Bool)
}

extension HighPriorityGestureModifier: RuntimeViewModifier {
    public static var baseName: String { "highPriorityGesture" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["including", "isEnabled"], maxUnlabeled: 1, modifier: "HighPriorityGestureModifier")
        guard let gesture = syntax.unlabeledArgument(at: 0).flatMap({ ParsedGesture(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "HighPriorityGestureModifier", argument: "gesture")
        }
        let including: GestureMask = try syntax.parseDefaultArgument(named: "including", default: .all, modifier: "HighPriorityGestureModifier")
        let isEnabled: Bool = try syntax.parseDefaultArgument(named: "isEnabled", default: true, modifier: "HighPriorityGestureModifier")
        self = .highPriorityGesture(gesture, including: including, isEnabled: isEnabled)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .highPriorityGesture(let gesture, let including, let isEnabled):
            HighPriorityGestureModifierBody(
                gesture: gesture,
                including: including,
                isEnabled: isEnabled,
                content: _content
            )
        }
    }
}

private struct HighPriorityGestureModifierBody<Content: View>: View {
    let gesture: ParsedGesture
    let including: GestureMask
    let isEnabled: Bool
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        if let activeNode, let activeSession {
            // Keep a single view branch when toggling `isEnabled` or frozen state so
            // child SwiftUI `@State` is never destroyed by `_ConditionalContent` flips.
            let effectiveMask: GestureMask = (isEnabled && !effectiveFrozen) ? including : .subviews
            content.highPriorityGesture(
                gesture.makeGesture(node: activeNode, session: activeSession),
                including: effectiveMask
            )
        } else {
            content
        }
    }
}

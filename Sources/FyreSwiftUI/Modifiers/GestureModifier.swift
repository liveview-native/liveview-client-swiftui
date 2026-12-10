import SwiftUI
import FyreBridge

/// Modifier for attaching gestures to views.
/// Gesture callbacks dispatch events to JavaScript.
///
/// Usage:
/// ```html
/// <!-- Simple gestures with callbacks -->
/// <vstack modifiers="gesture(DragGesture().onChanged(dragging).onEnded(dragEnd))">
/// <vstack modifiers="gesture(TapGesture(count: 2).onEnded(doubleTapped))">
///
/// <!-- Gestures without explicit callbacks use default event names -->
/// <vstack modifiers="gesture(DragGesture())">  <!-- dispatches "drag" and "dragEnd" -->
///
/// <!-- Composed gestures -->
/// <vstack modifiers="gesture(LongPressGesture().sequenced(before: DragGesture()).onEnded(dragAfterPress))">
/// <vstack modifiers="gesture(MagnificationGesture().simultaneously(with: RotationGesture()).onChanged(transform))">
/// <vstack modifiers="gesture(TapGesture().exclusively(before: LongPressGesture()).onEnded(tapOrPress))">
///
/// <!-- With gesture mask -->
/// <vstack modifiers="gesture(TapGesture().onEnded(tapped), including: .gesture)">
///
/// <!-- With isEnabled control -->
/// <vstack modifiers="gesture(TapGesture().onEnded(tapped), isEnabled: false)">
/// ```
///
/// JavaScript:
/// ```javascript
/// element.addEventListener("dragging", (e) => {
///     console.log("Drag location:", e.detail.location);
/// });
/// ```
public enum GestureModifier: @unchecked Sendable {
    case gesture(ParsedGesture, including: GestureMask, isEnabled: Bool)
}

extension GestureModifier: RuntimeViewModifier {
    public static var baseName: String { "gesture" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["including", "isEnabled"], maxUnlabeled: 1, modifier: "GestureModifier")
        guard let gesture = syntax.unlabeledArgument(at: 0).flatMap({ ParsedGesture(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "GestureModifier", argument: "gesture")
        }
        let including: GestureMask = try syntax.parseDefaultArgument(named: "including", default: .all, modifier: "GestureModifier")
        let isEnabled: Bool = try syntax.parseDefaultArgument(named: "isEnabled", default: true, modifier: "GestureModifier")
        self = .gesture(gesture, including: including, isEnabled: isEnabled)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .gesture(let gesture, let including, let isEnabled):
            GestureModifierBody(
                gesture: gesture,
                including: including,
                isEnabled: isEnabled,
                content: _content
            )
        }
    }
}

private struct GestureModifierBody<Content: View>: View {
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
            content.gesture(
                gesture.makeGesture(node: activeNode, session: activeSession),
                including: effectiveMask
            )
        } else {
            content
        }
    }
}

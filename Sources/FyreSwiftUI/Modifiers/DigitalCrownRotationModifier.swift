#if os(watchOS)
import SwiftUI
import FyreBridge

/// Modifier for tracking Digital Crown rotation on watchOS.
///
/// Supports the simplest form of digitalCrownRotation that takes a binding to a Double value.
///
/// Usage:
/// ```html
/// <vstack modifiers="digitalCrownRotation($crownValue)">
///     <text>Crown: {crownValue}</text>
/// </vstack>
/// ```
///
/// ## Event Handling
/// The binding dispatches a `{name}Changed` event when the crown is rotated:
/// ```javascript
/// element.addEventListener("crownvaluechanged", (event) => {
///     console.log("Crown rotation:", event.detail.value);
/// });
///
/// // Programmatically set the crown value:
/// element.setAttribute("crownvalue", "0.5");
/// ```
@MainActor
public enum DigitalCrownRotationModifier: @unchecked Sendable {
    /// digitalCrownRotation($binding)
    case binding(NodeBinding<Double>)
}

extension DigitalCrownRotationModifier: RuntimeViewModifier {
    public static var baseName: String { "digitalCrownRotation" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "DigitalCrownRotationModifier")
        guard let firstArg = syntax.unlabeledArgument(at: 0),
              let binding = NodeBinding<Double>(syntax: firstArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DigitalCrownRotationModifier", argument: "detent")
        }
        self = .binding(binding)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        DigitalCrownRotationModifierBody(modifier: self, content: _content)
    }
}

/// Internal view that resolves NodeBinding to Binding at runtime using environment.
private struct DigitalCrownRotationModifierBody: View {
    let modifier: DigitalCrownRotationModifier
    let content: DigitalCrownRotationModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        if !effectiveFrozen, let activeNode, let activeSession {
            switch modifier {
            case .binding(let nodeBinding):
                content.digitalCrownRotation(nodeBinding.binding(node: activeNode, session: activeSession))
            }
        } else {
            content
        }
    }
}
#endif

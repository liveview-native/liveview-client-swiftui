import SwiftUI
import FyreBridge

/// Modifier for enabling tab view customization.
@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
@MainActor
public enum TabViewCustomizationModifier: @unchecked Sendable {
    case customizationBinding(NodeBinding<TabViewCustomizationState>)
    case customizationNone
}

/// Placeholder state wrapper for `TabViewCustomization` bindings.
public struct TabViewCustomizationState: @unchecked Sendable {}

@available(iOS 18.0, macOS 15.0, tvOS 18.0, visionOS 2.0, watchOS 11.0, *)
extension TabViewCustomizationModifier: RuntimeViewModifier {
    public static var baseName: String { "tabViewCustomization" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS) || os(visionOS)
        try syntax.validateArguments(
            allowedLabels: [],
            maxUnlabeled: 1,
            modifier: "TabViewCustomizationModifier"
        )
        if let firstArg = syntax.unlabeledArgument(at: 0) {
            guard let nodeBinding = NodeBinding<TabViewCustomizationState>(syntax: firstArg.expression) else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "TabViewCustomizationModifier",
                    argument: "customization",
                    reason: "expected a $binding reference"
                )
            }
            self = .customizationBinding(nodeBinding)
            return
        }

        self = .customizationNone
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "TabViewCustomizationModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        TabViewCustomizationModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(iOS) || os(macOS) || os(visionOS)
@available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
private struct TabViewCustomizationModifierBody: View {
    let modifier: TabViewCustomizationModifier
    let content: TabViewCustomizationModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var customization = TabViewCustomization()

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        switch modifier {
        case .customizationBinding(let nodeBinding):
            content
                .tabViewCustomization($customization)
                .onChange(of: customization) { _, _ in
                    guard !frozen, let activeNode, let activeSession else { return }
                    activeSession.dispatchCustomEvent(
                        activeNode.id,
                        name: nodeBinding.eventName,
                        detailJSON: "{}"
                    )
                }
        case .customizationNone:
            content
                .tabViewCustomization($customization)
        }
    }
}
#endif

extension NodeBinding where Value == TabViewCustomizationState {
    @MainActor
    public func binding(node: FyreNode, session: FyreTabSession) -> Binding<TabViewCustomizationState> {
        let _ = node.attributes[self.attributeName]
        return Binding(
            get: { TabViewCustomizationState() },
            set: { _ in }
        )
    }

    @MainActor
    public func binding(node: FyreNode?, session: FyreTabSession?) -> Binding<TabViewCustomizationState> {
        guard let node, let session else {
            return .constant(TabViewCustomizationState())
        }
        return binding(node: node, session: session)
    }
}

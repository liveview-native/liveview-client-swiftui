import SwiftUI

/// Modifier for displaying an immersive environment picker on visionOS.
///
/// Usage:
/// ```html
/// <vstack modifiers="immersiveEnvironmentPicker(content: environmentOptions)">
///     <button template="environmentOptions">
///         <text template="label">Option 1</text>
///     </button>
/// </vstack>
/// ```
///
/// Note: This modifier is only available on visionOS.
#if os(visionOS)
public enum ImmersiveEnvironmentPickerModifier: @unchecked Sendable {
    case immersiveEnvironmentPicker(content: ViewReference)
}

extension ImmersiveEnvironmentPickerModifier: RuntimeViewModifier {
    public static var baseName: String { "immersiveEnvironmentPicker" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["content"], maxUnlabeled: 0, modifier: "ImmersiveEnvironmentPickerModifier")
        guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ImmersiveEnvironmentPickerModifier", argument: "content")
        }
        self = .immersiveEnvironmentPicker(content: content)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        ImmersiveEnvironmentPickerModifierBody(modifier: self, content: _content)
    }
}

private struct ImmersiveEnvironmentPickerModifierBody<Content: View>: View {
    let modifier: ImmersiveEnvironmentPickerModifier
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var activeNamespace: Namespace.ID? { fyreNamespace ?? fyreContext.namespace }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    var body: some View {
        switch modifier {
        case .immersiveEnvironmentPicker(content: let pickerContent):
            content.immersiveEnvironmentPicker {
                if let activeNode, let activeSession {
                    let resolvedContext = fyreContext.isAttached
                        ? fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen)
                        : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen)
                    pickerContent
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                        .environment(\.fyreStackAxis, nil)
                } else if let activeNode {
                    pickerContent
                        .environment(activeNode)
                        .environment(\.fyreContext, fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen))
                        .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                        .environment(\.fyreStackAxis, nil)
                } else if let activeSession {
                    pickerContent
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, FyreRenderContext(session: activeSession, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen))
                        .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                        .environment(\.fyreStackAxis, nil)
                } else {
                    pickerContent
                        .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                        .environment(\.fyreStackAxis, nil)
                }
            }
        }
    }
}
#endif
import SwiftUI
import FyreBridge

/// Inspector presentation modifier using NodeBinding for `$identifier` syntax.
///
/// ## Usage
/// ```html
/// <vstack modifiers='inspector(isPresented: $showInspector, content: inspectorContent)'>
///     <text template="inspectorContent">Inspector Content</text>
///     <button>
///         <text template="label">Show Inspector</text>
///     </button>
/// </vstack>
/// ```
@available(iOS 17.0, macOS 14.0, *)
@MainActor
public enum InspectorModifier: @unchecked Sendable {
    case isPresented(isPresented: NodeBinding<Bool>, content: ViewReference)
}

@available(iOS 17.0, macOS 14.0, *)
extension InspectorModifier: RuntimeViewModifier {
    public static var baseName: String { "inspector" }

    public init(syntax: ModifierCall) throws {
        #if os(iOS) || os(macOS)
        try syntax.validateArguments(allowedLabels: ["isPresented", "content"], maxUnlabeled: 0, modifier: "InspectorModifier")
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "InspectorModifier", argument: "isPresented")
        }
        guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "InspectorModifier", argument: "content")
        }
        self = .isPresented(isPresented: isPresented, content: content)
        #else
        throw ModifierParseError.noMatchingVariant(modifier: "InspectorModifier", errors: [])
        #endif
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if os(iOS) || os(macOS)
        InspectorModifierBody(modifier: self, content: _content)
        #else
        _content
        #endif
    }
}

#if os(iOS) || os(macOS)
@available(iOS 17.0, macOS 14.0, *)
private struct InspectorModifierBody: View {
    let modifier: InspectorModifier
    let content: InspectorModifier.Content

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
        if !effectiveFrozen, let activeNode, let activeSession {
            let resolvedContext = fyreContext.isAttached
                ? fyreContext.withNode(activeNode).withFrozenSnapshot(false)
                : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: false)
            switch modifier {
            case .isPresented(let isPresented, let inspectorContent):
                content.inspector(isPresented: isPresented.binding(node: activeNode, session: activeSession)) {
                    inspectorContent
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
            }
        } else {
            content
        }
    }
}
#endif
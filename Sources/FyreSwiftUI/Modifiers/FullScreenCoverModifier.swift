import SwiftUI
import FyreBridge

/// Full screen cover presentation modifier using NodeBinding for `$identifier` syntax.
///
/// ## Usage
/// ```html
/// <vstack modifiers='fullScreenCover(isPresented: $showCover, content: coverContent)'>
///     <text template="coverContent">Full Screen Content</text>
///     <button>
///         <text template="label">Show Cover</text>
///     </button>
/// </vstack>
/// ```
///
/// - Note: Only available on iOS/tvOS/watchOS. On macOS, this modifier has no effect.
@MainActor
public enum FullScreenCoverModifier: @unchecked Sendable {
    case isPresented(isPresented: NodeBinding<Bool>, content: ViewReference)
}

extension FullScreenCoverModifier: RuntimeViewModifier {
    public static var baseName: String { "fullScreenCover" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["isPresented", "content"], maxUnlabeled: 0, modifier: "FullScreenCoverModifier")
        guard let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FullScreenCoverModifier", argument: "isPresented")
        }
        guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "FullScreenCoverModifier", argument: "content")
        }
        self = .isPresented(isPresented: isPresented, content: content)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        FullScreenCoverModifierBody(modifier: self, content: _content)
    }
}

private struct FullScreenCoverModifierBody: View {
    let modifier: FullScreenCoverModifier
    let content: FullScreenCoverModifier.Content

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
            case .isPresented(let isPresented, let coverContent):
                #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
                content.fullScreenCover(isPresented: isPresented.binding(node: activeNode, session: activeSession)) {
                    coverContent
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
                #else
                // fullScreenCover is not available on macOS, fall back to sheet
                content.sheet(isPresented: isPresented.binding(node: activeNode, session: activeSession)) {
                    coverContent
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                        .environment(\.fyreContext, resolvedContext)
                        .environment(\.fyreIsFrozenSnapshot, false)
                        .environment(\.fyreStackAxis, nil)
                }
                #endif
            }
        } else {
            content
        }
    }
}

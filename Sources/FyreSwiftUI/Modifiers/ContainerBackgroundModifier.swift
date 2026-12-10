import SwiftUI

/// Modifier for setting container background.
///
/// Usage:
/// ```html
/// <vstack modifiers="containerBackground(.blue, for: .automatic)">...</vstack>
/// <vstack modifiers="containerBackground(for: .automatic, content: bgContent)">...</vstack>
/// ```
#if os(iOS) || os(tvOS) || os(macOS) || os(watchOS)
@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
public enum ContainerBackgroundModifier: @unchecked Sendable {
    case containerBackgroundStyle(AnyShapeStyle, for: ContainerBackgroundPlacement)
    case containerBackgroundContent(for: ContainerBackgroundPlacement, alignment: Alignment, content: ViewReference)
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ContainerBackgroundModifier: RuntimeViewModifier {
    public static var baseName: String { "containerBackground" }

    public init(syntax: ModifierCall) throws {
        // Content-based variant: containerBackground(for:, alignment:, content:)
        if syntax.argument(named: "content") != nil || syntax.argument(named: "alignment") != nil {
            try syntax.validateArguments(allowedLabels: ["for", "alignment", "content"], maxUnlabeled: 0, modifier: "ContainerBackgroundModifier")
            guard let placement = syntax.argument(named: "for").flatMap({ ContainerBackgroundPlacement(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ContainerBackgroundModifier", argument: "for")
            }
            guard let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "ContainerBackgroundModifier", argument: "content")
            }
            let alignment: Alignment = try syntax.parseDefaultArgument(named: "alignment", default: .center, modifier: "ContainerBackgroundModifier")
            self = .containerBackgroundContent(for: placement, alignment: alignment, content: content)
            return
        }

        // Style-based variant: containerBackground(_ style, for:)
        try syntax.validateArguments(allowedLabels: ["for"], maxUnlabeled: 1, modifier: "ContainerBackgroundModifier")
        guard let style = syntax.unlabeledArgument(at: 0).flatMap({ AnyShapeStyle(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContainerBackgroundModifier", argument: "style")
        }
        guard let placement = syntax.argument(named: "for").flatMap({ ContainerBackgroundPlacement(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "ContainerBackgroundModifier", argument: "for")
        }
        self = .containerBackgroundStyle(style, for: placement)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .containerBackgroundStyle(let style, for: let placement):
            _content.containerBackground(style, for: placement)
        case .containerBackgroundContent(for: let placement, alignment: let alignment, content: let content):
            ContainerBackgroundSlotBody(content: _content, placement: placement, alignment: alignment, viewRef: content)
        }
    }
}

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
private struct ContainerBackgroundSlotBody<Content: View>: View {
    let content: Content
    let placement: ContainerBackgroundPlacement
    let alignment: Alignment
    let viewRef: ViewReference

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
        content.containerBackground(for: placement, alignment: alignment) {
            if let activeNode, let activeSession {
                let resolvedContext = fyreContext.isAttached
                    ? fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen)
                    : FyreRenderContext(session: activeSession, node: activeNode, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen)
                viewRef
                    .environment(activeNode)
                    .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                    .environment(\.fyreContext, resolvedContext)
                    .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                    .environment(\.fyreStackAxis, nil)
            } else if let activeNode {
                viewRef
                    .environment(activeNode)
                    .environment(\.fyreContext, fyreContext.withNode(activeNode).withFrozenSnapshot(effectiveFrozen))
                    .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                    .environment(\.fyreStackAxis, nil)
            } else if let activeSession {
                viewRef
                    .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                    .environment(\.fyreContext, FyreRenderContext(session: activeSession, namespace: activeNamespace, isFrozenSnapshot: effectiveFrozen))
                    .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                    .environment(\.fyreStackAxis, nil)
            } else {
                viewRef
                    .environment(\.fyreIsFrozenSnapshot, effectiveFrozen)
                    .environment(\.fyreStackAxis, nil)
            }
        }
    }
}
#endif

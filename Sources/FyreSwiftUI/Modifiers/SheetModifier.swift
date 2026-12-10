import SwiftUI
import FyreBridge

/// Sheet presentation modifier using `NodeBinding` for `$identifier` syntax.
@MainActor
public enum SheetModifier: @unchecked Sendable {
    case isPresented(isPresented: NodeBinding<Bool>, content: ViewReference)
}

extension SheetModifier: RuntimeViewModifier {
    public static var baseName: String { "sheet" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["isPresented", "content"],
            maxUnlabeled: 0,
            modifier: "SheetModifier"
        )
        guard let isPresentedArg = syntax.argument(named: "isPresented") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SheetModifier", argument: "isPresented")
        }
        guard let isPresented = NodeBinding<Bool>(syntax: isPresentedArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SheetModifier",
                argument: "isPresented",
                reason: "expected a $binding reference"
            )
        }
        guard let contentArg = syntax.argument(named: "content") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "SheetModifier", argument: "content")
        }
        guard let content = ViewReference(syntax: contentArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "SheetModifier",
                argument: "content",
                reason: "expected a template slot identifier"
            )
        }
        self = .isPresented(isPresented: isPresented, content: content)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        SheetModifierBody(modifier: self, content: _content)
    }
}

private struct SheetModifierBody: View {
    let modifier: SheetModifier
    let content: SheetModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let activeNamespace = fyreNamespace ?? fyreContext.namespace
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        if let activeNode, let activeSession {
            let boundContext = FyreRenderContext(
                session: activeSession,
                node: activeNode,
                namespace: activeNamespace,
                isFrozenSnapshot: frozen
            )
            switch modifier {
            case .isPresented(let isPresented, let sheetContent):
                let binding = frozen ? .constant(false) : isPresented.binding(node: activeNode, session: activeSession)
                content.sheet(isPresented: binding) {
                    sheetContent
                        .environment(\.fyreStackAxis, nil)
                        .environment(\.fyreContext, boundContext)
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                }
            }
        } else {
            content
        }
    }
}

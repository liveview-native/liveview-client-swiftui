import SwiftUI
import SwiftSyntax
import FyreBridge

/// Sheet presentation modifier using `NodeBinding` for `$identifier` syntax.
@MainActor
public enum SheetModifier: @unchecked Sendable {
    case isPresented(isPresented: NodeBinding<Bool>, content: ViewReference)
}

extension SheetModifier: RuntimeViewModifier {
    public static var baseName: String { "sheet" }

    public init(syntax: FunctionCallExprSyntax) throws {
        if let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .isPresented(isPresented: isPresented, content: content)
            return
        }

        throw ModifierParseError.noMatchingVariant(modifier: "SheetModifier", errors: [])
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
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let node, let session {
            switch modifier {
            case .isPresented(let isPresented, let sheetContent):
                content.sheet(isPresented: isPresented.binding(node: node, session: session)) {
                    sheetContent
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
            }
        } else {
            content
        }
    }
}

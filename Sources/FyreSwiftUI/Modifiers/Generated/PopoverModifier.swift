import SwiftUI
import SwiftSyntax
import FyreBridge

/// Popover presentation modifier using NodeBinding for `$identifier` syntax.
///
/// ## Usage
/// ```html
/// <button modifiers='popover(isPresented: $showPopover, content: popoverContent)'>
///     <text template="label">Show Popover</text>
///     <text template="popoverContent">Popover Content</text>
/// </button>
/// ```
@MainActor
public enum PopoverModifier: @unchecked Sendable {
    case isPresented(isPresented: NodeBinding<Bool>, content: ViewReference)
}

extension PopoverModifier: RuntimeViewModifier {
    public static var baseName: String { "popover" }

    public init(syntax: FunctionCallExprSyntax) throws {
        if let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .isPresented(isPresented: isPresented, content: content)
            return
        }
        
        throw ModifierParseError.noMatchingVariant(modifier: "PopoverModifier", errors: [])
    }
    
    @ViewBuilder
    public func body(content _content: Content) -> some View {
        PopoverModifierBody(modifier: self, content: _content)
    }
}

private struct PopoverModifierBody: View {
    let modifier: PopoverModifier
    let content: PopoverModifier.Content
    
    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace
    
    var body: some View {
        if let node, let session {
            switch modifier {
            case .isPresented(let isPresented, let popoverContent):
                #if os(tvOS) || os(watchOS)
                content.sheet(isPresented: isPresented.binding(node: node, session: session)) {
                    popoverContent
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
                #else
                content.popover(isPresented: isPresented.binding(node: node, session: session)) {
                    popoverContent
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
                #endif
            }
        } else {
            content
        }
    }
}

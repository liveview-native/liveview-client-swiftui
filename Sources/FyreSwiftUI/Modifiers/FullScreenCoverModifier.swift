import SwiftUI
import SwiftSyntax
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

    public init(syntax: FunctionCallExprSyntax) throws {
        if let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .isPresented(isPresented: isPresented, content: content)
            return
        }
        
        throw ModifierParseError.noMatchingVariant(modifier: "FullScreenCoverModifier", errors: [])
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
    
    var body: some View {
        if let node, let session {
            switch modifier {
            case .isPresented(let isPresented, let coverContent):
                #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
                content.fullScreenCover(isPresented: isPresented.binding(node: node, session: session)) {
                    coverContent
                        .environment(node)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
                #else
                // fullScreenCover is not available on macOS, fall back to sheet
                content.sheet(isPresented: isPresented.binding(node: node, session: session)) {
                    coverContent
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

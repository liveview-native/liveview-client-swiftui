import SwiftUI
import SwiftSyntax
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

    public init(syntax: FunctionCallExprSyntax) throws {
        #if os(iOS) || os(macOS)
        if let isPresented = syntax.argument(named: "isPresented").flatMap({ NodeBinding<Bool>(syntax: $0.expression) }),
           let content = syntax.argument(named: "content").flatMap({ ViewReference(syntax: $0.expression) }) {
            self = .isPresented(isPresented: isPresented, content: content)
            return
        }
        #endif

        throw ModifierParseError.noMatchingVariant(modifier: "InspectorModifier", errors: [])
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

    var body: some View {
        if let node, let session {
            switch modifier {
            case .isPresented(let isPresented, let inspectorContent):
                content.inspector(isPresented: isPresented.binding(node: node, session: session)) {
                    inspectorContent
                }
            }
        } else {
            content
        }
    }
}
#endif
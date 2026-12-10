import SwiftUI
import FyreBridge

#if os(visionOS)
/// Ornament modifier for visionOS.
///
/// ## Usage
/// ```html
/// <vstack modifiers='ornament(attachmentAnchor: .scene(.bottom), ornament: bottomControls)'>
///     <text>Main Content</text>
///     <hstack template="bottomControls">
///         <button><text template="label">Play</text></button>
///         <button><text template="label">Pause</text></button>
///     </hstack>
/// </vstack>
/// ```
@MainActor
public enum OrnamentModifier: @unchecked Sendable {
    case ornament(
        visibility: Visibility,
        attachmentAnchor: OrnamentAttachmentAnchor,
        contentAlignment: Alignment,
        ornament: ViewReference
    )
}

extension OrnamentModifier: RuntimeViewModifier {
    public static var baseName: String { "ornament" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["visibility", "attachmentAnchor", "contentAlignment", "ornament"],
            maxUnlabeled: 0,
            modifier: "OrnamentModifier"
        )
        let visibility: Visibility = try syntax.parseDefaultArgument(
            named: "visibility",
            default: .automatic,
            modifier: "OrnamentModifier"
        )

        guard let anchorArg = syntax.argument(named: "attachmentAnchor") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OrnamentModifier", argument: "attachmentAnchor")
        }
        guard let attachmentAnchor = OrnamentAttachmentAnchor(syntax: anchorArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OrnamentModifier",
                argument: "attachmentAnchor",
                reason: "could not parse '\(anchorArg.expression.boundedDescription())' as OrnamentAttachmentAnchor"
            )
        }

        let contentAlignment: Alignment = try syntax.parseDefaultArgument(
            named: "contentAlignment",
            default: .center,
            modifier: "OrnamentModifier"
        )

        guard let ornamentArg = syntax.argument(named: "ornament") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OrnamentModifier", argument: "ornament")
        }
        guard let ornament = ViewReference(syntax: ornamentArg.expression) else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OrnamentModifier",
                argument: "ornament",
                reason: "expected a template slot identifier"
            )
        }

        self = .ornament(visibility: visibility, attachmentAnchor: attachmentAnchor, contentAlignment: contentAlignment, ornament: ornament)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        OrnamentModifierBody(modifier: self, content: _content)
    }
}

private struct OrnamentModifierBody: View {
    let modifier: OrnamentModifier
    let content: OrnamentModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let activeNamespace = fyreNamespace ?? fyreContext.namespace
        let boundContext = activeNode.map { fyreContext.withNode($0) } ?? fyreContext

        switch modifier {
        case .ornament(let visibility, let attachmentAnchor, let contentAlignment, let ornamentContent):
            let alignment3D = Alignment3D(
                horizontal: contentAlignment.horizontal,
                vertical: contentAlignment.vertical,
                depth: .center
            )
            content.ornament(visibility: visibility, attachmentAnchor: attachmentAnchor, contentAlignment: alignment3D) {
                if let activeSession {
                    ornamentContent
                        .environment(\.fyreStackAxis, nil)
                        .environment(\.fyreContext, boundContext)
                        .environment(activeNode)
                        .fyreSessionEnvironment(activeSession, namespace: activeNamespace)
                } else {
                    ornamentContent
                        .environment(\.fyreStackAxis, nil)
                        .environment(\.fyreContext, boundContext)
                        .environment(activeNode)
                }
            }
        }
    }
}
#endif

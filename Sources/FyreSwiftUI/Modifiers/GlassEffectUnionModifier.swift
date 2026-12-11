import SwiftUI

/// Modifier for glass effect unions.
///
/// Associates any Liquid Glass effects defined within this view to a union with the
/// provided identifier on OS 26+. On pre-26 OS versions and visionOS, renders content
/// transparently without the effect.
///
/// Usage:
/// ```xml
/// <NamespaceContext id="glassUnion">
///     <Button style='glassEffect().glassEffectUnion(id: "controls", namespace: glassUnion)'>
///         <Text template="label">Action</Text>
///     </Button>
/// </NamespaceContext>
/// ```
public enum GlassEffectUnionModifier: @unchecked Sendable {
    case glassEffectUnion(id: AnyHashableSendable?, namespace: String)
}

extension GlassEffectUnionModifier: RuntimeViewModifier {
    public static var baseName: String { "glassEffectUnion" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["id", "namespace"], maxUnlabeled: 0, modifier: "GlassEffectUnionModifier")

        // Parse id as optional (nil, string, int, double, bool, or identifier).
        let id: AnyHashableSendable?
        if let idArg = syntax.argument(named: "id") {
            if idArg.expression.isNil {
                id = nil
            } else if let parsedId = AnyHashableSendable(syntax: idArg.expression) {
                id = parsedId
            } else if let identifierName = idArg.expression.identifierName {
                id = AnyHashableSendable(identifierName)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "GlassEffectUnionModifier",
                    argument: "id",
                    reason: "expected string, number, identifier, or nil"
                )
            }
        } else {
            id = nil
        }

        // Parse namespace as identifier (e.g., glassUnion) or string literal (e.g., "glassUnion").
        let namespaceId: String
        if let namespaceArg = syntax.argument(named: "namespace") {
            if let identifierName = namespaceArg.expression.identifierName {
                namespaceId = identifierName
            } else if let stringLiteral = String(syntax: namespaceArg.expression) {
                namespaceId = stringLiteral
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "GlassEffectUnionModifier",
                    argument: "namespace",
                    reason: "expected namespace identifier or string literal"
                )
            }
        } else {
            throw ModifierParseError.missingRequiredArgument(modifier: "GlassEffectUnionModifier", argument: "namespace")
        }

        self = .glassEffectUnion(id: id, namespace: namespaceId)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            switch self {
            case .glassEffectUnion(let id, let namespaceId):
                GlassEffectUnionModifierBody(id: id, namespaceId: namespaceId, content: _content)
            }
        } else {
            _content
        }
        #else
        _content
        #endif
    }
}

#if !os(visionOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
private struct GlassEffectUnionModifierBody<Content: View>: View {
    let id: AnyHashableSendable?
    let namespaceId: String
    let content: Content

    @Environment(\.namespaces) private var namespaces

    var body: some View {
        if let namespace = namespaces[namespaceId] {
            content.glassEffectUnion(id: id, namespace: namespace)
        } else {
            // Namespace not found - render content without the effect.
            content
        }
    }
}
#endif

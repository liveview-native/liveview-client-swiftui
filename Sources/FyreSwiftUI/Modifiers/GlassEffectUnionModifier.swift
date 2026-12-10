import SwiftUI
import SwiftSyntax

/// Modifier for glass effect unions.
///
/// Associates any Liquid Glass effects defined within this view to a union with the provided identifier.
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
public enum GlassEffectUnionModifier: @unchecked Sendable {
    case glassEffectUnion(id: AnyHashableSendable?, namespace: String)
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
extension GlassEffectUnionModifier: RuntimeViewModifier {
    public static var baseName: String { "glassEffectUnion" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []
        do {
            try syntax.validateArguments(allowedLabels: ["id", "namespace"], maxUnlabeled: 0, modifier: "GlassEffectUnionModifier")

            // Parse id as optional (nil, string, int, double, or identifier)
            let id: AnyHashableSendable?
            if let idArg = syntax.argument(named: "id") {
                if idArg.expression.is(NilLiteralExprSyntax.self) {
                    id = nil
                } else if let parsedId = AnyHashableSendable(syntax: idArg.expression) {
                    id = parsedId
                } else if let identifierName = idArg.expression.as(DeclReferenceExprSyntax.self)?.baseName.text {
                    id = AnyHashableSendable(identifierName)
                } else {
                    throw ModifierParseError.invalidArgumentValue(modifier: "GlassEffectUnionModifier", argument: "id", reason: "expected string, number, identifier, or nil")
                }
            } else {
                id = nil
            }

            // Parse namespace as identifier (e.g., glassUnion) or string literal (e.g., "glassUnion")
            let namespaceId: String
            if let identifierName = syntax.argument(named: "namespace")?.expression.as(DeclReferenceExprSyntax.self)?.baseName.text {
                namespaceId = identifierName
            } else if let stringLiteral = syntax.argument(named: "namespace").flatMap({ String(syntax: $0.expression) }) {
                namespaceId = stringLiteral
            } else {
                throw ModifierParseError.missingRequiredArgument(modifier: "GlassEffectUnionModifier", argument: "namespace")
            }

            self = .glassEffectUnion(id: id, namespace: namespaceId)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "GlassEffectUnionModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        GlassEffectUnionModifierBody(modifier: self, content: _content)
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
private struct GlassEffectUnionModifierBody<Content: View>: View {
    let modifier: GlassEffectUnionModifier
    let content: Content

    @Environment(\.namespaces) private var namespaces

    var body: some View {
        switch modifier {
        case .glassEffectUnion(let id, let namespaceId):
            if let namespace = namespaces[namespaceId] {
                content.glassEffectUnion(id: id, namespace: namespace)
            } else {
                content
            }
        }
    }
}
#endif

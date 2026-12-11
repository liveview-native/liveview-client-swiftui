import SwiftUI

/// Modifier for glass effect IDs.
///
/// Associates an identity value to Liquid Glass effects defined within a view,
/// enabling fluid morphing transitions between glass elements on OS 26+.
/// On pre-26 OS versions and visionOS, renders content transparently without the effect.
///
/// Usage:
/// ```xml
/// <NamespaceContext id="glassAnimation">
///     <Button style='glassEffect().glassEffectID("mainButton", in: glassAnimation)'>
///         <Text template="label">Button</Text>
///     </Button>
/// </NamespaceContext>
/// ```
///
/// Parameters:
/// - `id`: A unique identifier for the glass effect (string, int, double, bool, identifier, or `nil`).
/// - `in`: The namespace identifier (references a parent `<NamespaceContext id="...">`).
public enum GlassEffectIDModifier: @unchecked Sendable {
    case glassEffectID(id: AnyHashableSendable?, in: String)
}

extension GlassEffectIDModifier: RuntimeViewModifier {
    public static var baseName: String { "glassEffectID" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["in"], maxUnlabeled: 1, modifier: "GlassEffectIDModifier")

        // Parse id - can be nil, string, int, double, bool, or identifier.
        let id: AnyHashableSendable?
        if let firstArg = syntax.unlabeledArgument(at: 0) {
            if firstArg.expression.isNil {
                id = nil
            } else if let parsedId = AnyHashableSendable(syntax: firstArg.expression) {
                id = parsedId
            } else if let identifierName = firstArg.expression.identifierName {
                id = AnyHashableSendable(identifierName)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "GlassEffectIDModifier",
                    argument: "id",
                    reason: "expected string, number, identifier, or nil"
                )
            }
        } else {
            throw ModifierParseError.missingRequiredArgument(modifier: "GlassEffectIDModifier", argument: "id")
        }

        // Parse namespace as identifier (e.g., heroAnimation) or string literal (e.g., "heroAnimation").
        let namespaceId: String
        if let inArg = syntax.argument(named: "in") {
            if let identifierName = inArg.expression.identifierName {
                namespaceId = identifierName
            } else if let stringLiteral = String(syntax: inArg.expression) {
                namespaceId = stringLiteral
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "GlassEffectIDModifier",
                    argument: "in",
                    reason: "expected namespace identifier or string literal"
                )
            }
        } else {
            throw ModifierParseError.missingRequiredArgument(modifier: "GlassEffectIDModifier", argument: "in")
        }

        self = .glassEffectID(id: id, in: namespaceId)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        #if !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            switch self {
            case .glassEffectID(let id, let namespaceId):
                GlassEffectIDBody(id: id, namespaceId: namespaceId, content: _content)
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
private struct GlassEffectIDBody<Content: View>: View {
    let id: AnyHashableSendable?
    let namespaceId: String
    let content: Content

    @Environment(\.namespaces) private var namespaces

    var body: some View {
        if let namespace = namespaces[namespaceId] {
            content.glassEffectID(id, in: namespace)
        } else {
            // Namespace not found - render content without the effect.
            content
        }
    }
}
#endif

public struct AnyHashableSendable: Hashable, @unchecked Sendable, SyntaxConvertible {
    let value: AnyHashable

    public init?(syntax: ModifierExpr) {
        guard let value = AnyHashable(syntax: syntax)
        else { return nil }
        self.value = value
    }

    init(_ value: some Hashable & Sendable) {
        self.value = AnyHashable(value)
    }
}

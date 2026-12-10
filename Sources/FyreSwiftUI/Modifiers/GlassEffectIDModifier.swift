import SwiftUI

/// Modifier for glass effect IDs.
///
/// Associates an identity value to Liquid Glass effects defined within a view,
/// enabling fluid morphing transitions between glass elements.
///
/// Usage:
/// ```html
/// <!-- First, create a namespace context -->
/// <namespacecontext id="glassAnimation">
///     <!-- Then use glassEffectID on views with glassEffect that should animate together -->
///     <button modifiers="glassEffect().glassEffectID('mainButton', in: glassAnimation)">
///         <text template="label">Button</text>
///     </button>
/// </namespacecontext>
/// ```
///
/// Parameters:
/// - `id`: A unique identifier for the glass effect (string, int, or identifier). Pass nil to remove association.
/// - `in`: The namespace identifier (references a parent `<namespacecontext id="...">`)
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
public enum GlassEffectIDModifier: @unchecked Sendable {
    case glassEffectID(id: AnyHashableSendable?, in: String)
}

extension GlassEffectIDModifier: RuntimeViewModifier {
    public static var baseName: String { "glassEffectID" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            do {
                try syntax.validateArguments(allowedLabels: ["in"], maxUnlabeled: 1, modifier: "GlassEffectIDModifier")

                // Parse id - can be nil, string, int, etc.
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

                // Parse namespace as identifier (e.g., heroAnimation) or string literal (e.g., "heroAnimation")
                let namespaceId: String
                if let identifierName = syntax.argument(named: "in")?.expression.identifierName {
                    namespaceId = identifierName
                } else if let stringLiteral = syntax.argument(named: "in").flatMap({ String(syntax: $0.expression) }) {
                    namespaceId = stringLiteral
                } else {
                    throw ModifierParseError.missingRequiredArgument(modifier: "GlassEffectIDModifier", argument: "in")
                }

                self = .glassEffectID(id: id, in: namespaceId)
                return
            } catch {
                errors.append(error)
            }
        }
        throw ModifierParseError.noMatchingVariant(modifier: "GlassEffectIDModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
            GlassEffectIDBody(modifier: self, content: _content)
        } else {
            _content
        }
    }
}

@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)
private struct GlassEffectIDBody<Content: View>: View {
    let modifier: GlassEffectIDModifier
    let content: Content

    @Environment(\.namespaces) private var namespaces

    var body: some View {
        switch modifier {
        case .glassEffectID(let id, let namespaceId):
            if let namespace = namespaces[namespaceId] {
                content.glassEffectID(id, in: namespace)
            } else {
                // Namespace not found - render content without the effect
                content
            }
        }
    }
}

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
#endif

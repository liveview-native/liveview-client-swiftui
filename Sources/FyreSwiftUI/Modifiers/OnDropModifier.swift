import SwiftUI
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling dropped content using the `onDrop` API with `UTType` arrays.
#if os(iOS) || os(macOS)
public enum OnDropModifier: @unchecked Sendable {
    case onDrop(of: [UTType], isTargeted: String?, perform: String)
}

extension OnDropModifier: RuntimeViewModifier {
    public static var baseName: String { "onDrop" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["of", "isTargeted", "perform"],
            maxUnlabeled: 0,
            modifier: "OnDropModifier"
        )

        guard let ofArg = syntax.argument(named: "of") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnDropModifier", argument: "of")
        }
        let supportedTypes = try Self.parseContentTypes(from: ofArg.expression)

        let isTargeted: String?
        if let targetArg = syntax.argument(named: "isTargeted") {
            if targetArg.expression.isNil {
                isTargeted = nil
            } else if let rawName = targetArg.expression.identifierName ?? String(syntax: targetArg.expression) {
                let stripped = rawName.hasPrefix("$") ? String(rawName.dropFirst()) : rawName
                guard !stripped.isEmpty else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "OnDropModifier",
                        argument: "isTargeted",
                        reason: "empty binding or event identifier"
                    )
                }
                isTargeted = stripped
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnDropModifier",
                    argument: "isTargeted",
                    reason: "expected a $binding, identifier, string literal, or nil"
                )
            }
        } else {
            isTargeted = nil
        }

        let perform: String
        if let performArg = syntax.argument(named: "perform") {
            guard let name = performArg.expression.identifierName ?? String(syntax: performArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnDropModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "drop"
        }

        self = .onDrop(of: supportedTypes, isTargeted: isTargeted, perform: perform)
    }

    private static func parseContentTypes(from expr: ModifierExpr) throws -> [UTType] {
        guard case .array(let elements) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnDropModifier",
                argument: "of",
                reason: "expected an array of UTType or UTI identifier strings"
            )
        }
        var result: [UTType] = []
        result.reserveCapacity(elements.count)
        for element in elements {
            if let utType = UTType(syntax: element) {
                result.append(utType)
            } else if let member = element.memberName(allowingBase: "UTType"),
                      let fallback = Self.additionalUTType(named: member) {
                result.append(fallback)
            } else if let identifier = String(syntax: element) {
                guard !identifier.isEmpty, let utType = UTType(identifier) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "OnDropModifier",
                        argument: "of",
                        reason: "unknown UTI identifier '\(identifier)'"
                    )
                }
                result.append(utType)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnDropModifier",
                    argument: "of",
                    reason: "could not parse '\(element.boundedDescription())' as UTType or UTI string"
                )
            }
        }
        return result
    }

    private static func additionalUTType(named name: String) -> UTType? {
        switch name {
        case "url": return .url
        case "fileURL": return .fileURL
        case "utf8PlainText": return .utf8PlainText
        case "utf16PlainText": return .utf16PlainText
        case "commaSeparatedText": return .commaSeparatedText
        case "tabSeparatedText": return .tabSeparatedText
        case "utf8TabSeparatedText": return .utf8TabSeparatedText
        default: return nil
        }
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .onDrop(let supportedTypes, let isTargeted, let perform):
            OnDropModifierBody(
                supportedTypes: supportedTypes,
                performEvent: perform,
                isTargetedEvent: isTargeted,
                content: _content
            )
        }
    }
}

private struct OnDropModifierBody<Content: View>: View {
    let supportedTypes: [UTType]
    let performEvent: String
    let isTargetedEvent: String?
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    @State private var isTargeted = false

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let activeSession = session ?? fyreContext.session
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.onDrop(of: supportedTypes, isTargeted: makeIsTargetedBinding(activeNode: activeNode, activeSession: activeSession, frozen: frozen)) { providers, location in
            guard !frozen, let activeNode, let activeSession else { return false }
            let x = Double(location.x)
            let y = Double(location.y)
            activeSession.dispatchCustomEvent(
                activeNode.id,
                name: performEvent,
                detail: [
                    "location": ["x": x.isFinite ? x : 0, "y": y.isFinite ? y : 0],
                    "providerCount": providers.count
                ]
            )
            return true
        }
    }

    private func makeIsTargetedBinding(
        activeNode: FyreNode?,
        activeSession: FyreTabSession?,
        frozen: Bool
    ) -> Binding<Bool>? {
        guard let isTargetedEvent else { return nil }
        return Binding(
            get: { isTargeted },
            set: { newValue in
                guard isTargeted != newValue else { return }
                isTargeted = newValue
                guard !frozen, let activeNode, let activeSession else { return }
                activeSession.dispatchCustomEvent(
                    activeNode.id,
                    name: isTargetedEvent,
                    detail: ["isTargeted": newValue]
                )
            }
        )
    }
}
#endif

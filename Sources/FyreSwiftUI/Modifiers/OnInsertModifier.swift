import SwiftUI
import FyreBridge
import UniformTypeIdentifiers

/// Modifier for handling insert actions on dynamic view content (e.g., `ForEach`).
/// Propagates the insert action through `EnvironmentValues.fyreDynamicListActions`
/// without replacing `content`.
public enum OnInsertModifier: Sendable {
    case onInsert(of: [UTType], perform: String)
}

extension OnInsertModifier: RuntimeViewModifier {
    public static var baseName: String { "onInsert" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(
            allowedLabels: ["of", "perform"],
            maxUnlabeled: 0,
            modifier: "OnInsertModifier"
        )

        guard let ofArg = syntax.argument(named: "of") else {
            throw ModifierParseError.missingRequiredArgument(modifier: "OnInsertModifier", argument: "of")
        }

        let contentTypes = try Self.parseContentTypes(from: ofArg.expression)

        let perform: String
        if let performArg = syntax.argument(named: "perform") {
            guard let name = performArg.expression.identifierName ?? String(syntax: performArg.expression),
                  !name.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnInsertModifier",
                    argument: "perform",
                    reason: "expected an event name identifier or string literal"
                )
            }
            perform = name
        } else {
            perform = "insert"
        }

        self = .onInsert(of: contentTypes, perform: perform)
    }

    private static func parseContentTypes(from expr: ModifierExpr) throws -> [UTType] {
        guard case .array(let elements) = expr else {
            throw ModifierParseError.invalidArgumentValue(
                modifier: "OnInsertModifier",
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
                        modifier: "OnInsertModifier",
                        argument: "of",
                        reason: "unknown UTI identifier '\(identifier)'"
                    )
                }
                result.append(utType)
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "OnInsertModifier",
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
        case .onInsert(let contentTypes, let perform):
            OnInsertModifierBody(
                contentTypes: contentTypes,
                eventName: perform,
                content: _content
            )
        }
    }
}

private struct OnInsertModifierBody<Content: View>: View {
    let contentTypes: [UTType]
    let eventName: String
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    var body: some View {
        let activeNode = node ?? fyreContext.node
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot

        content.transformEnvironment(\.fyreDynamicListActions) { actions in
            guard !frozen, let activeNode else { return }
            actions.onInsert = FyreDynamicListActions.InsertAction(
                ownerNodeID: activeNode.id,
                contentTypes: contentTypes,
                eventName: eventName
            )
        }
    }
}

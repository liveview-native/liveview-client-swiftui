import Foundation
import SwiftUI
import FyreBridge

/// Modifier for setting the default focused view within a scope.
/// Coordinates focus state via `FyreTabSession` and `NodeBinding`.
#if os(iOS) || os(macOS) || os(tvOS) || os(watchOS)
public enum DefaultFocusModifier: @unchecked Sendable {
    case defaultFocus(NodeBinding<String>, String, priority: DefaultFocusEvaluationPriority)
}

@available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension DefaultFocusModifier: RuntimeViewModifier {
    public static var baseName: String { "defaultFocus" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["priority"], maxUnlabeled: 2, modifier: "DefaultFocusModifier")

        guard let binding = syntax.unlabeledArgument(at: 0).flatMap({ NodeBinding<String>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DefaultFocusModifier", argument: "binding")
        }

        guard let valueArg = syntax.unlabeledArgument(at: 1),
              let value = valueArg.expression.memberName ?? String(syntax: valueArg.expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DefaultFocusModifier", argument: "value")
        }

        let priority: DefaultFocusEvaluationPriority = try syntax.parseDefaultArgument(
            named: "priority",
            default: .automatic,
            modifier: "DefaultFocusModifier"
        )

        self = .defaultFocus(binding, value, priority: priority)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .defaultFocus(let binding, let value, let priority):
            DefaultFocusBody(binding: binding, value: value, priority: priority, content: _content)
        }
    }
}

@MainActor
private enum DefaultFocusCodec {
    static let jsonEncoder = JSONEncoder()
}

@available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
private struct DefaultFocusBody<Content: View>: View {
    @MainActor
    private static var jsonEncoder: JSONEncoder { DefaultFocusCodec.jsonEncoder }

    let binding: NodeBinding<String>
    let value: String
    let priority: DefaultFocusEvaluationPriority
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @FocusState private var focusedField: String?
    @State private var hasSuppressedEcho = false
    @State private var suppressedEchoTarget: String?

    private var activeNode: FyreNode? { node ?? fyreContext.node }
    private var activeSession: FyreTabSession? { session ?? fyreContext.session }
    private var effectiveFrozen: Bool { isFrozenSnapshot || fyreContext.isFrozenSnapshot }

    @MainActor
    private static func encodeDetailJSON(_ value: String?) -> String {
        if let value,
           let encoded = try? jsonEncoder.encode(value),
           let json = String(data: encoded, encoding: .utf8) {
            return #"{"value":\#(json)}"#
        }
        return #"{"value":null}"#
    }

    var body: some View {
        if !effectiveFrozen, let activeNode, let activeSession {
            content
                .defaultFocus($focusedField, value, priority: priority)
                .onAppear {
                    let attrValue = activeNode.attributeValue(for: binding.attributeName)
                    if focusedField != attrValue {
                        suppressedEchoTarget = attrValue
                        hasSuppressedEcho = true
                        focusedField = attrValue
                    }
                }
                .onChange(of: activeNode.attributes[binding.attributeName]) { _, newValue in
                    if focusedField != newValue {
                        suppressedEchoTarget = newValue
                        hasSuppressedEcho = true
                        focusedField = newValue
                    }
                }
                .onChange(of: focusedField) { _, newValue in
                    guard !effectiveFrozen else { return }
                    if hasSuppressedEcho, suppressedEchoTarget == newValue {
                        hasSuppressedEcho = false
                        suppressedEchoTarget = nil
                        return
                    }
                    hasSuppressedEcho = false
                    suppressedEchoTarget = nil

                    if newValue == value {
                        if activeSession.pendingFocusNodeID != activeNode.id {
                            activeSession.setFocus(activeNode.id)
                        }
                        if activeNode.attributeValue(for: binding.attributeName) != value {
                            activeSession.updateBinding(
                                activeNode.id,
                                attributeName: binding.attributeName,
                                value: value,
                                eventName: binding.eventName,
                                detailJSON: Self.encodeDetailJSON(value)
                            )
                        }
                    } else {
                        if activeSession.pendingFocusNodeID == activeNode.id {
                            activeSession.setFocus(nil)
                        }
                        if newValue == nil {
                            if activeNode.attributeValue(for: binding.attributeName) == value {
                                activeSession.updateBinding(
                                    activeNode.id,
                                    attributeName: binding.attributeName,
                                    value: nil,
                                    eventName: binding.eventName,
                                    detailJSON: #"{"value":null}"#
                                )
                            }
                        } else if activeNode.attributeValue(for: binding.attributeName) != newValue {
                            activeSession.updateBinding(
                                activeNode.id,
                                attributeName: binding.attributeName,
                                value: newValue,
                                eventName: binding.eventName,
                                detailJSON: Self.encodeDetailJSON(newValue)
                            )
                        }
                    }
                }
        } else {
            content
        }
    }
}

// MARK: - DefaultFocusEvaluationPriority SyntaxConvertible

@available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension DefaultFocusEvaluationPriority: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "DefaultFocusEvaluationPriority") else { return nil }
        switch name {
        case "automatic":
            self = .automatic
        case "userInitiated":
            self = .userInitiated
        default:
            return nil
        }
    }
}
#endif

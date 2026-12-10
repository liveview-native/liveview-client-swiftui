import Foundation
import SwiftUI
import SwiftSyntax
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

    public init(syntax: FunctionCallExprSyntax) throws {
        guard let binding = syntax.arguments.first.flatMap({ NodeBinding<String>(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DefaultFocusModifier", argument: "binding")
        }

        guard syntax.arguments.count > 1,
              let value = syntax.arguments[syntax.arguments.index(after: syntax.arguments.startIndex)]
                  .expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
                ?? String(syntax: syntax.arguments[syntax.arguments.index(after: syntax.arguments.startIndex)].expression) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "DefaultFocusModifier", argument: "value")
        }

        let priority = syntax.argument(named: "priority")
            .flatMap({ DefaultFocusEvaluationPriority(syntax: $0.expression) }) ?? .automatic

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

@available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
private struct DefaultFocusBody<Content: View>: View {
    let binding: NodeBinding<String>
    let value: String
    let priority: DefaultFocusEvaluationPriority
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var focusedField: String?

    var body: some View {
        if let node, let session {
            content
                .defaultFocus($focusedField, value, priority: priority)
                .onAppear {
                    if let attrValue = node.attributeValue(for: binding.attributeName) {
                        focusedField = attrValue
                    }
                }
                .onChange(of: focusedField) { _, newValue in
                    session.setFocus(newValue == value ? node.id : nil)
                    let detailJSON: String
                    if let newValue,
                       let encoded = try? JSONEncoder().encode(newValue),
                       let json = String(data: encoded, encoding: .utf8) {
                        detailJSON = #"{"value":\#(json)}"#
                    } else {
                        detailJSON = #"{"value":null}"#
                    }
                    session.updateBinding(
                        node.id,
                        attributeName: binding.attributeName,
                        value: newValue,
                        eventName: binding.eventName,
                        detailJSON: detailJSON
                    )
                }
        } else {
            content
        }
    }
}

// MARK: - DefaultFocusEvaluationPriority SyntaxConvertible

@available(iOS 17.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension DefaultFocusEvaluationPriority: SyntaxConvertible {
    public init?(syntax: some SyntaxProtocol) {
        if let memberAccess = syntax.as(MemberAccessExprSyntax.self),
           memberAccess.base == nil {
            switch memberAccess.declName.baseName.text {
            case "automatic":
                self = .automatic
            case "userInitiated":
                self = .userInitiated
            default:
                return nil
            }
            return
        }
        return nil
    }
}
#endif

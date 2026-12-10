import SwiftUI

/// Modifier for making views provide copyable string content.
/// The payload is a string array that can be copied via the system Copy command.
///
/// Usage:
/// ```html
/// <!-- Simple copyable with single string -->
/// <text modifiers='copyable("text to copy")'>Copy me</text>
///
/// <!-- Copyable with array of strings -->
/// <text modifiers='copyable(["item1", "item2"])'>Copy items</text>
/// ```
///
/// Note: This simplified implementation uses String as the Transferable type.
/// The original SwiftUI modifier supports any Transferable type, but at runtime
/// we can only support String payloads.
#if os(macOS)
@available(macOS 13.0, *)
public enum CopyableModifier: @unchecked Sendable {
    case copyable(payload: [String])
}

@available(macOS 13.0, *)
extension CopyableModifier: RuntimeViewModifier {
    public static var baseName: String { "copyable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "CopyableModifier")
        guard let arg0 = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "CopyableModifier", argument: "payload")
        }

        // Try to parse as array of strings: copyable(["a", "b"])
        if case .array(let elements) = arg0.expression {
            var strings: [String] = []
            strings.reserveCapacity(elements.count)
            for element in elements {
                guard let value = String(syntax: element) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "CopyableModifier",
                        argument: "payload",
                        reason: "every array element must be a String literal"
                    )
                }
                strings.append(value)
            }
            guard !strings.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "CopyableModifier",
                    argument: "payload",
                    reason: "payload array cannot be empty"
                )
            }
            self = .copyable(payload: strings)
            return
        }

        // Try to parse as single string: copyable("text")
        if let singleString = String(syntax: arg0.expression) {
            self = .copyable(payload: [singleString])
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "CopyableModifier",
            argument: "payload",
            reason: "expected String or [String]"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .copyable(let payload):
            _content.copyable(payload)
        }
    }
}
#endif

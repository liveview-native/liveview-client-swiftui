import SwiftUI

/// Modifier for making views provide cuttable string content.
/// The payload is a string array that can be cut via the system Cut command.
///
/// Usage:
/// ```html
/// <!-- Simple cuttable with single string -->
/// <text modifiers='cuttable("text to cut")'>Cut me</text>
///
/// <!-- Cuttable with array of strings -->
/// <text modifiers='cuttable(["item1", "item2"])'>Cut items</text>
/// ```
///
/// Note: This simplified implementation uses String as the Transferable type.
/// The original SwiftUI modifier supports any Transferable type, but at runtime
/// we can only support String payloads.
///
/// Note: This modifier is only available on macOS 13.0+.
#if os(macOS)
@available(macOS 13.0, *)
public enum CuttableModifier: @unchecked Sendable {
    case cuttable(payload: [String])
}

@available(macOS 13.0, *)
extension CuttableModifier: RuntimeViewModifier {
    public static var baseName: String { "cuttable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "CuttableModifier")
        guard let arg0 = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "CuttableModifier", argument: "payload")
        }

        // Try to parse as array of strings: cuttable(["a", "b"])
        if case .array(let elements) = arg0.expression {
            var strings: [String] = []
            strings.reserveCapacity(elements.count)
            for element in elements {
                guard let value = String(syntax: element) else {
                    throw ModifierParseError.invalidArgumentValue(
                        modifier: "CuttableModifier",
                        argument: "payload",
                        reason: "every array element must be a String literal"
                    )
                }
                strings.append(value)
            }
            guard !strings.isEmpty else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "CuttableModifier",
                    argument: "payload",
                    reason: "payload array cannot be empty"
                )
            }
            self = .cuttable(payload: strings)
            return
        }

        // Try to parse as single string: cuttable("text")
        if let singleString = String(syntax: arg0.expression) {
            self = .cuttable(payload: [singleString])
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "CuttableModifier",
            argument: "payload",
            reason: "expected String or [String]"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .cuttable(let payload):
            _content.cuttable(for: String.self) { payload }
        }
    }
}
#endif

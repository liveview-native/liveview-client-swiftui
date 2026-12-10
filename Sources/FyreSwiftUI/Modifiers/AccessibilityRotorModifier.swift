import SwiftUI
import FyreBridge

/// Accessibility rotor modifier supporting custom label and system rotors.
@MainActor
public enum AccessibilityRotorModifier: @unchecked Sendable {
    case labelEntries(label: String, entries: String)
    case systemRotorEntries(systemRotor: AccessibilitySystemRotor, entries: String)
}

extension AccessibilityRotorModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityRotor" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["entries"], maxUnlabeled: 1, modifier: "AccessibilityRotorModifier")

        guard let arg0 = syntax.unlabeledArgument(at: 0) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "label or systemRotor")
        }
        guard let entries = syntax.argument(named: "entries").flatMap({ String(syntax: $0.expression) }) else {
            throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "entries")
        }

        if let systemRotor = AccessibilitySystemRotor(syntax: arg0.expression) {
            self = .systemRotorEntries(systemRotor: systemRotor, entries: entries)
            return
        }

        if let label = String(syntax: arg0.expression) {
            self = .labelEntries(label: label, entries: entries)
            return
        }

        throw ModifierParseError.invalidArgumentValue(
            modifier: "AccessibilityRotorModifier",
            argument: "label",
            reason: "expected AccessibilitySystemRotor or String"
        )
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        AccessibilityRotorModifierBody(modifier: self, content: _content)
    }
}

private struct AccessibilityRotorModifierBody: View {
    let modifier: AccessibilityRotorModifier
    let content: AccessibilityRotorModifier.Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.namespaces) private var namespaces

    private var activeNode: FyreNode? { node ?? fyreContext.node }

    var body: some View {
        if let activeNode {
            switch modifier {
            case .labelEntries(let label, let entries):
                content.accessibilityRotor(label) {
                    makeEntries(entries, node: activeNode)
                }
            case .systemRotorEntries(let systemRotor, let entries):
                content.accessibilityRotor(systemRotor) {
                    makeEntries(entries, node: activeNode)
                }
            }
        } else {
            content
        }
    }

    private struct ResolvedRotorEntry: Identifiable {
        let id: FyreNodeID
        let label: String
        let targetID: String
        let namespace: Namespace.ID
    }

    @AccessibilityRotorContentBuilder
    func makeEntries(_ template: String, node: FyreNode) -> some AccessibilityRotorContent {
        let resolved: [ResolvedRotorEntry] = node.childNodes(in: template, default: false).compactMap { child in
            guard child.tagName == "AccessibilityRotorEntry",
                  let namespace = namespaces[child.attributeValue(for: "namespace") ?? ""] else {
                return nil
            }
            return ResolvedRotorEntry(
                id: child.id,
                label: child.attributeValue(for: "label") ?? "",
                targetID: child.attributeValue(for: "id") ?? "",
                namespace: namespace
            )
        }
        ForEach(resolved) { entry in
            AccessibilityRotorEntry(entry.label, entry.targetID, in: entry.namespace)
        }
    }
}

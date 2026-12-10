import SwiftUI
import SwiftSyntax
import FyreBridge

/// Accessibility rotor modifier supporting custom label and system rotors.
@MainActor
public enum AccessibilityRotorModifier: @unchecked Sendable {
    case labelEntries(label: String, entries: String)
    case systemRotorEntries(systemRotor: AccessibilitySystemRotor, entries: String)
}

extension AccessibilityRotorModifier: RuntimeViewModifier {
    public static var baseName: String { "accessibilityRotor" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        do {
            guard let systemRotor = (syntax.arguments.first).flatMap({ AccessibilitySystemRotor(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "systemRotor")
            }
            guard let entries = syntax.argument(named: "entries").flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "entries")
            }
            self = .systemRotorEntries(systemRotor: systemRotor, entries: entries)
            return
        } catch {
            errors.append(error)
        }

        do {
            guard let label = (syntax.arguments.first).flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "label")
            }
            guard let entries = syntax.argument(named: "entries").flatMap({ String(syntax: $0.expression) }) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "AccessibilityRotorModifier", argument: "entries")
            }
            self = .labelEntries(label: label, entries: entries)
            return
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "AccessibilityRotorModifier", errors: errors)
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
    @Environment(\.namespaces) private var namespaces

    var body: some View {
        if let node {
            switch modifier {
            case .labelEntries(let label, let entries):
                content.accessibilityRotor(label) {
                    makeEntries(entries, node: node)
                }
            case .systemRotorEntries(let systemRotor, let entries):
                content.accessibilityRotor(systemRotor) {
                    makeEntries(entries, node: node)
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

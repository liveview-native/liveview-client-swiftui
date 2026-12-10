import SwiftUI
import SwiftSyntax
import FyreBridge

/// Modifier for associating destination views with navigation values.
///
/// ## Usage with String values
/// ```html
/// <list modifiers="navigationDestination(for: String.self, destination: itemDetail)">
///     <navigationlink value="item1">
///         <text template="label">Item 1</text>
///     </navigationlink>
///     <group template="itemDetail">
///         <text>Detail view</text>
///     </group>
/// </list>
/// ```
///
/// ## Usage with isPresented binding
/// ```html
/// <vstack
///     showDetail="false"
///     modifiers="navigationDestination(isPresented: $showDetail, destination: detailView)"
/// >
///     <group template="detailView">
///         <text>Detail Content</text>
///     </group>
/// </vstack>
/// ```
public enum NavigationDestinationModifier: @unchecked Sendable {
    /// Value-based navigation destination (for use with NavigationLink value="...")
    case forValue(identifier: String, destination: ViewReference)
    /// Boolean binding-based navigation destination
    case isPresented(NodeBinding<Bool>, destination: ViewReference)
}

extension NavigationDestinationModifier: RuntimeViewModifier {
    public static var baseName: String { "navigationDestination" }

    public init(syntax: FunctionCallExprSyntax) throws {
        var errors: [Error] = []

        // Try parsing .navigationDestination(isPresented: $showDetail, destination: detailView)
        do {
            try syntax.validateArguments(allowedLabels: ["isPresented", "destination"], maxUnlabeled: 0, modifier: "NavigationDestinationModifier")
            guard let isPresentedArg = syntax.argument(named: "isPresented"),
                  let isPresented = NodeBinding<Bool>(syntax: isPresentedArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "NavigationDestinationModifier", argument: "isPresented")
            }
            guard let destinationArg = syntax.argument(named: "destination"),
                  let destination = ViewReference(syntax: destinationArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "NavigationDestinationModifier", argument: "destination")
            }
            self = .isPresented(isPresented, destination: destination)
            return
        } catch {
            errors.append(error)
        }

        // Try parsing .navigationDestination(for: String.self, destination: itemDetail)
        // or .navigationDestination(for: item, destination: itemDetail)
        do {
            try syntax.validateArguments(allowedLabels: ["for", "destination"], maxUnlabeled: 0, modifier: "NavigationDestinationModifier")
            guard let forArg = syntax.argument(named: "for") else {
                throw ModifierParseError.missingRequiredArgument(modifier: "NavigationDestinationModifier", argument: "for")
            }
            guard let destinationArg = syntax.argument(named: "destination"),
                  let destination = ViewReference(syntax: destinationArg.expression) else {
                throw ModifierParseError.missingRequiredArgument(modifier: "NavigationDestinationModifier", argument: "destination")
            }

            if let declRef = forArg.expression.as(DeclReferenceExprSyntax.self) {
                self = .forValue(identifier: declRef.baseName.text, destination: destination)
                return
            }

            if let memberAccess = forArg.expression.as(MemberAccessExprSyntax.self),
               memberAccess.declName.baseName.text == "self",
               let typeName = memberAccess.base?.as(DeclReferenceExprSyntax.self)?.baseName.text,
               typeName == "String" {
                self = .forValue(identifier: typeName, destination: destination)
                return
            }

            throw ModifierParseError.invalidArgumentValue(
                modifier: "NavigationDestinationModifier",
                argument: "for",
                reason: "expected String.self or an identifier"
            )
        } catch {
            errors.append(error)
        }

        throw ModifierParseError.noMatchingVariant(modifier: "NavigationDestinationModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .forValue(let identifier, let destination):
            NavigationDestinationForValueBody<Content>(
                identifier: identifier,
                destination: destination,
                content: _content
            )
        case .isPresented(let isPresented, let destination):
            NavigationDestinationIsPresentedBody<Content>(
                isPresented: isPresented,
                destination: destination,
                content: _content
            )
        }
    }
}

/// Helper view for value-based navigation destination
private struct NavigationDestinationForValueBody<Content: View>: View {
    let identifier: String
    let destination: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let node, let session {
            // Use String as the navigation value type
            content.navigationDestination(for: String.self) { value in
                // Set the navigation value on the destination's environment
                destination
                    .environment(node)
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
                    .environment(\.navigationValue, value)
            }
        } else {
            content
        }
    }
}

/// Helper view for isPresented-based navigation destination
private struct NavigationDestinationIsPresentedBody<Content: View>: View {
    let isPresented: NodeBinding<Bool>
    let destination: ViewReference
    let content: Content

    @Environment(FyreNode.self) private var node: FyreNode?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let node, let session {
            content.navigationDestination(isPresented: isPresented.binding(node: node, session: session)) {
                destination
                    .environment(node)
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
        } else {
            content
        }
    }
}

// MARK: - Navigation Value Environment Key

private struct NavigationValueKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// The current navigation value passed from a NavigationLink
    var navigationValue: String? {
        get { self[NavigationValueKey.self] }
        set { self[NavigationValueKey.self] = newValue }
    }
}

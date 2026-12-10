import SwiftUI

/// Modifier for ignoring safe area insets.
///
/// Usage:
/// ```html
/// <vstack modifiers="ignoresSafeArea()">
/// <vstack modifiers="ignoresSafeArea(.keyboard)">
/// <vstack modifiers="ignoresSafeArea(.all, edges: .bottom)">
/// ```
public enum IgnoresSafeAreaModifier: @unchecked Sendable {
    case ignoresSafeArea(SafeAreaRegions, edges: Edge.Set)
}

extension IgnoresSafeAreaModifier: RuntimeViewModifier {
    public static var baseName: String { "ignoresSafeArea" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: ["edges"], maxUnlabeled: 1, modifier: "IgnoresSafeAreaModifier")
        let regions: SafeAreaRegions = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "regions", default: .all, modifier: "IgnoresSafeAreaModifier")
        let edges: Edge.Set = try syntax.parseDefaultArgument(named: "edges", default: .all, modifier: "IgnoresSafeAreaModifier")
        self = .ignoresSafeArea(regions, edges: edges)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .ignoresSafeArea(let regions, let edges):
            _content.ignoresSafeArea(regions, edges: edges)
        }
    }
}

import SwiftUI

/// Generated modifier enum for EquatableModifier modifiers.
///
/// In a runtime modifier system where `Content` is opaque (`ViewModifier.Content`),
/// SwiftUI's native structural diffing and `@Observable` fine-grained invalidation
/// already avoid redundant subtree re-evaluations. Passing `content` through directly
/// preserves SwiftUI diffing without defeating it via per-render wrapper identity.
public enum EquatableModifier: @unchecked Sendable {
    case equatable
}

extension EquatableModifier: RuntimeViewModifier {
    public static var baseName: String { "equatable" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 0, modifier: "EquatableModifier")
        self = .equatable
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .equatable:
            _content
        }
    }
}
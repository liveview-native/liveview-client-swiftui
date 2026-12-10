#if os(iOS) || os(visionOS)
import SwiftUI
import SwiftSyntax

/// Modifier for `listSectionMargins` (iOS 26.0+, visionOS 26.0+).
public enum ListSectionMarginsModifier: @unchecked Sendable {
    case listSectionMargins(SwiftUICore.Edge.Set, CoreFoundation.CGFloat?)
}

extension ListSectionMarginsModifier: RuntimeViewModifier {
    public static var baseName: String { "listSectionMargins" }

    public init(syntax: FunctionCallExprSyntax) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 2, modifier: "ListSectionMarginsModifier")
        let value0: SwiftUICore.Edge.Set = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "edges", default: .all, modifier: "ListSectionMarginsModifier")
        let value1: CoreFoundation.CGFloat? = try syntax.parseOptionalUnlabeledArgument(at: 1, name: "length", modifier: "ListSectionMarginsModifier")
        self = .listSectionMargins(value0, value1)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .listSectionMargins(let value0, let value1):
            if #available(iOS 26.0, visionOS 26.0, *) {
                _content.listSectionMargins(value0, value1)
            } else {
                _content
            }
        }
    }
}
#endif

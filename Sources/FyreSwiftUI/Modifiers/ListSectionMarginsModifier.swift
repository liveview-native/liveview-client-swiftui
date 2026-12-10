#if os(iOS) || os(visionOS)
import SwiftUI

/// Modifier for `listSectionMargins` (iOS 26.0+, visionOS 26.0+).
public enum ListSectionMarginsModifier: @unchecked Sendable {
    case listSectionMargins(SwiftUICore.Edge.Set, CoreFoundation.CGFloat?)
}

extension ListSectionMarginsModifier: RuntimeViewModifier {
    public static var baseName: String { "listSectionMargins" }

    public init(syntax: ModifierCall) throws {
        try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 2, modifier: "ListSectionMarginsModifier")
        let value0: SwiftUICore.Edge.Set = try syntax.parseDefaultUnlabeledArgument(at: 0, name: "edges", default: .all, modifier: "ListSectionMarginsModifier")
        let value1: CoreFoundation.CGFloat?
        if let arg1 = syntax.unlabeledArgument(at: 1) {
            if arg1.expression.isNil {
                value1 = nil
            } else if let parsed = CoreFoundation.CGFloat(nonNegativeFiniteSyntax: arg1.expression) {
                value1 = parsed
            } else {
                throw ModifierParseError.invalidArgumentValue(
                    modifier: "ListSectionMarginsModifier",
                    argument: "length",
                    reason: "length must be finite and >= 0, or nil"
                )
            }
        } else {
            value1 = nil
        }
        self = .listSectionMargins(value0, value1)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .listSectionMargins(let value0, let value1):
            if #available(iOS 26.0, visionOS 26.0, *) {
                if let value1 {
                    if value1.isFinite, value1 >= 0 {
                        _content.listSectionMargins(value0, value1)
                    } else {
                        _content
                    }
                } else {
                    _content.listSectionMargins(value0, Optional<CoreFoundation.CGFloat>.none)
                }
            } else {
                _content
            }
        }
    }
}
#endif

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
        var errors: [Error] = []
        do {
            let value0: SwiftUICore.Edge.Set = (syntax.arguments.count > 0 ? syntax.arguments[0] : nil).flatMap({ SwiftUICore.Edge.Set(syntax: $0.expression) }) ?? .all
            let value1: CoreFoundation.CGFloat? = (syntax.arguments.count > 1 ? syntax.arguments[1] : nil).flatMap({ CoreFoundation.CGFloat(syntax: $0.expression) }) ?? nil
            self = .listSectionMargins(value0, value1)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "ListSectionMarginsModifier", errors: errors)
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

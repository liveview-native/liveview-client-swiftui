import SwiftUI

public struct AnyDisclosureGroupStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil else { return nil }

        switch name {
        case "automatic":
            self.style = .automatic
        default:
            return nil
        }
    }
}

#if !os(tvOS) && !os(watchOS)
@MainActor
private func _unboxDisclosureGroupStyle(style: some DisclosureGroupStyle, on view: some View) -> AnyView {
    AnyView(view.disclosureGroupStyle(style))
}
#endif

extension View {
    @MainActor
    func disclosureGroupStyle(_ style: AnyDisclosureGroupStyle) -> AnyView {
        #if !os(tvOS) && !os(watchOS)
        switch style.style {
        case .automatic:
            return _unboxDisclosureGroupStyle(style: AutomaticDisclosureGroupStyle(), on: self)
        }
        #else
        return AnyView(self)
        #endif
    }
}

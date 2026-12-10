import SwiftUI

public struct AnyGroupBoxStyle: SyntaxConvertible, Sendable {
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
private func _unboxGroupBoxStyle(style: some GroupBoxStyle, on view: some View) -> AnyView {
    AnyView(view.groupBoxStyle(style))
}
#endif

extension View {
    @MainActor
    func groupBoxStyle(_ style: AnyGroupBoxStyle) -> AnyView {
        #if !os(tvOS) && !os(watchOS)
        switch style.style {
        case .automatic:
            return _unboxGroupBoxStyle(style: DefaultGroupBoxStyle(), on: self)
        }
        #else
        return AnyView(self)
        #endif
    }
}

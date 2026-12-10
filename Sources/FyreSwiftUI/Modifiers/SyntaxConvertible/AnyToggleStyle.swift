import SwiftUI

public struct AnyToggleStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        #if !os(tvOS)
        case button
        #endif
        case `switch`
        #if os(macOS)
        case checkbox
        #endif
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil else { return nil }

        switch name {
        case "automatic":
            self.style = .automatic
        #if !os(tvOS)
        case "button":
            self.style = .button
        #endif
        case "switch":
            self.style = .switch
        #if os(macOS)
        case "checkbox":
            self.style = .checkbox
        #endif
        default:
            return nil
        }
    }
}

@MainActor
private func _unboxToggleStyle(style: some ToggleStyle, on view: some View) -> AnyView {
    AnyView(view.toggleStyle(style))
}

extension View {
    @MainActor
    func toggleStyle(_ style: AnyToggleStyle) -> AnyView {
        switch style.style {
        case .automatic:
            return _unboxToggleStyle(style: DefaultToggleStyle(), on: self)
        #if !os(tvOS)
        case .button:
            return _unboxToggleStyle(style: ButtonToggleStyle(), on: self)
        #endif
        case .switch:
            return _unboxToggleStyle(style: SwitchToggleStyle(), on: self)
        #if os(macOS)
        case .checkbox:
            return _unboxToggleStyle(style: CheckboxToggleStyle(), on: self)
        #endif
        }
    }
}

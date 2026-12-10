import SwiftUI
import SwiftSyntax

public struct AnyPickerStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        case inline
        #if !os(watchOS)
        case menu
        case segmented
        #endif
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        case navigationLink
        #endif
        #if !os(tvOS) && !os(watchOS)
        case palette
        #endif
        #if os(iOS) || os(watchOS)
        case wheel
        #endif
    }

    let style: Style

    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else { return nil }

        switch memberAccess.declName.baseName.text {
        case "automatic":
            self.style = .automatic
        case "inline":
            self.style = .inline
        #if !os(watchOS)
        case "menu":
            self.style = .menu
        case "segmented":
            self.style = .segmented
        #endif
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        case "navigationLink":
            self.style = .navigationLink
        #endif
        #if !os(tvOS) && !os(watchOS)
        case "palette":
            self.style = .palette
        #endif
        #if os(iOS) || os(watchOS)
        case "wheel":
            self.style = .wheel
        #endif
        default:
            return nil
        }
    }
}

@MainActor
private func _unboxPickerStyle(style: some PickerStyle, on view: some View) -> AnyView {
    AnyView(view.pickerStyle(style))
}

extension View {
    @MainActor
    func pickerStyle(_ style: AnyPickerStyle) -> AnyView {
        switch style.style {
        case .automatic:
            return _unboxPickerStyle(style: DefaultPickerStyle(), on: self)
        case .inline:
            return _unboxPickerStyle(style: InlinePickerStyle(), on: self)
        #if !os(watchOS)
        case .menu:
            return _unboxPickerStyle(style: MenuPickerStyle(), on: self)
        case .segmented:
            return _unboxPickerStyle(style: SegmentedPickerStyle(), on: self)
        #endif
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        case .navigationLink:
            return _unboxPickerStyle(style: NavigationLinkPickerStyle(), on: self)
        #endif
        #if !os(tvOS) && !os(watchOS)
        case .palette:
            return _unboxPickerStyle(style: PalettePickerStyle(), on: self)
        #endif
        #if os(iOS) || os(watchOS)
        case .wheel:
            return _unboxPickerStyle(style: WheelPickerStyle(), on: self)
        #endif
        }
    }
}

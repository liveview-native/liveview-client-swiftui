import SwiftUI

/// Type-erased WindowStyle for runtime parsing.
/// Available on macOS 13+ and visionOS 1+.
#if os(macOS) || os(visionOS)
@available(macOS 13.0, visionOS 1.0, *)
public struct AnyWindowStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        case plain
        #if os(macOS)
        case hiddenTitleBar
        case titleBar
        #endif
        #if os(visionOS)
        case volumetric
        #endif
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil else { return nil }

        switch name {
        case "automatic":
            self.style = .automatic
        case "plain":
            self.style = .plain
        #if os(macOS)
        case "hiddenTitleBar":
            self.style = .hiddenTitleBar
        case "titleBar":
            self.style = .titleBar
        #endif
        #if os(visionOS)
        case "volumetric":
            self.style = .volumetric
        #endif
        default:
            return nil
        }
    }
}

#if os(macOS)
@MainActor
@available(macOS 13.0, *)
private func _unboxWindowStyle(style: some WindowStyle, on view: some View) -> AnyView {
    AnyView(view.presentedWindowStyle(style))
}
#endif

extension View {
    @MainActor
    @available(macOS 13.0, visionOS 1.0, *)
    func presentedWindowStyle(_ style: AnyWindowStyle) -> AnyView {
        #if os(macOS)
        switch style.style {
        case .automatic:
            return _unboxWindowStyle(style: .automatic, on: self)
        case .plain:
            return _unboxWindowStyle(style: .plain, on: self)
        case .hiddenTitleBar:
            return _unboxWindowStyle(style: .hiddenTitleBar, on: self)
        case .titleBar:
            return _unboxWindowStyle(style: .titleBar, on: self)
        }
        #else
        // `View.presentedWindowStyle(_:)` is explicitly `@available(visionOS, unavailable)` in Apple's visionOS SDK
        // (only `Scene.windowStyle(_:)` is available on visionOS).
        return AnyView(self)
        #endif
    }
}
#endif

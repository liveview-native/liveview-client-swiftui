import SwiftUI
import SwiftSyntax

public struct AnyDatePickerStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        #if !os(tvOS) && !os(watchOS)
        case compact
        case graphical
        #endif
        #if os(iOS) || os(watchOS)
        case wheel
        #endif
        #if os(macOS)
        case field
        case stepperField
        #endif
    }

    let style: Style

    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self),
              memberAccess.base == nil else { return nil }

        switch memberAccess.declName.baseName.text {
        case "automatic":
            self.style = .automatic
        #if !os(tvOS) && !os(watchOS)
        case "compact":
            self.style = .compact
        case "graphical":
            self.style = .graphical
        #endif
        #if os(iOS) || os(watchOS)
        case "wheel":
            self.style = .wheel
        #endif
        #if os(macOS)
        case "field":
            self.style = .field
        case "stepperField":
            self.style = .stepperField
        #endif
        default:
            return nil
        }
    }
}

#if !os(tvOS)
@MainActor
private func _unboxDatePickerStyle(style: some DatePickerStyle, on view: some View) -> AnyView {
    AnyView(view.datePickerStyle(style))
}
#endif

extension View {
    @MainActor
    func datePickerStyle(_ style: AnyDatePickerStyle) -> AnyView {
        #if !os(tvOS)
        switch style.style {
        case .automatic:
            return _unboxDatePickerStyle(style: DefaultDatePickerStyle(), on: self)
        #if !os(watchOS)
        case .compact:
            return _unboxDatePickerStyle(style: CompactDatePickerStyle(), on: self)
        case .graphical:
            return _unboxDatePickerStyle(style: GraphicalDatePickerStyle(), on: self)
        #endif
        #if os(iOS) || os(watchOS)
        case .wheel:
            return _unboxDatePickerStyle(style: WheelDatePickerStyle(), on: self)
        #endif
        #if os(macOS)
        case .field:
            return _unboxDatePickerStyle(style: FieldDatePickerStyle(), on: self)
        case .stepperField:
            return _unboxDatePickerStyle(style: StepperFieldDatePickerStyle(), on: self)
        #endif
        }
        #else
        return AnyView(self)
        #endif
    }
}

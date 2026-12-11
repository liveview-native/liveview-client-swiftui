import SwiftUI

public struct AnyPrimitiveButtonStyle: PrimitiveButtonStyle, @preconcurrency SyntaxConvertible {
    let style: any PrimitiveButtonStyle

    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil else { return nil }

        switch name {
        case "automatic":
            self.style = .automatic
        case "bordered":
            self.style = .bordered
        case "borderedProminent":
            self.style = .borderedProminent
        case "borderless":
            self.style = .borderless
        #if os(tvOS)
        case "card":
            self.style = .card
        #endif
        #if !os(visionOS)
        case "glass":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
                self.style = .glass
            } else {
                self.style = .bordered
            }
        case "glassProminent":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *) {
                self.style = .glassProminent
            } else {
                self.style = .borderedProminent
            }
        #endif
        case "plain":
            self.style = .plain
        default:
            return nil
        }
    }

    public func makeBody(configuration: Configuration) -> some View {
        AnyView(style.makeBody(configuration: configuration))
    }
}

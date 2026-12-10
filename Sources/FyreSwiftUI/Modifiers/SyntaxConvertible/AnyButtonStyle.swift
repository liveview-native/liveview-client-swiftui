import SwiftUI

public struct AnyButtonStyle: PrimitiveButtonStyle, @preconcurrency SyntaxConvertible {
    let style: any PrimitiveButtonStyle

    public init?(syntax: ModifierExpr) {
        return nil
    }

    public func makeBody(configuration: Configuration) -> some View {
        AnyView(style.makeBody(configuration: configuration))
    }
}

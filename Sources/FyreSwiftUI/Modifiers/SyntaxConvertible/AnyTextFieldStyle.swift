import SwiftUI
import SwiftSyntax

public struct AnyTextFieldStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        case plain
        #if !os(tvOS) && !os(watchOS)
        case roundedBorder
        #endif
    }

    let style: Style

    public init?(syntax: some SyntaxProtocol) {
        guard let memberAccess = syntax.as(MemberAccessExprSyntax.self)
        else { return nil }

        guard memberAccess.base == nil else {
            return nil
        }

        switch memberAccess.declName.baseName.text {
        case "automatic":
            self.style = .automatic
        case "plain":
            self.style = .plain
        #if !os(tvOS) && !os(watchOS)
        case "roundedBorder":
            self.style = .roundedBorder
        #endif
        default:
            return nil
        }
    }
}

extension View {
    @MainActor
    @ViewBuilder
    func textFieldStyle(_ style: AnyTextFieldStyle) -> some View {
        switch style.style {
        case .automatic:
            self.textFieldStyle(.automatic)
        case .plain:
            self.textFieldStyle(.plain)
        #if !os(tvOS) && !os(watchOS)
        case .roundedBorder:
            self.textFieldStyle(.roundedBorder)
        #endif
        }
    }
}

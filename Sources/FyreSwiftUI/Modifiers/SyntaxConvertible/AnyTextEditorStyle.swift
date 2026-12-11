import SwiftUI

#if !os(tvOS) && !os(watchOS)
public struct AnyTextEditorStyle: TextEditorStyle, @preconcurrency SyntaxConvertible {
    let style: any TextEditorStyle

    public init?(syntax: ModifierExpr) {
        if let name = syntax.memberName(allowingBase: "TextEditorStyle") {
            switch name {
            case "automatic":
                self.style = .automatic
            case "plain":
                self.style = .plain
            default:
                return nil
            }
            return
        }

        if syntax.memberName(allowingBase: "AutomaticTextEditorStyle") == "automatic" {
            self.style = .automatic
            return
        }

        if syntax.memberName(allowingBase: "PlainTextEditorStyle") == "plain" {
            self.style = .plain
            return
        }

        if case .call(let call) = syntax, call.arguments.isEmpty {
            if call.isInitializerCall(for: "AutomaticTextEditorStyle", allowImplicitInit: false) {
                self.style = .automatic
                return
            }
            if call.isInitializerCall(for: "PlainTextEditorStyle", allowImplicitInit: false) {
                self.style = .plain
                return
            }
        }

        return nil
    }

    public func makeBody(configuration: Configuration) -> some View {
        // TextEditorStyleConfiguration provides direct access to the styled TextEditor
        // We need to return the styled view properly
        switch self.style {
        case _ as AutomaticTextEditorStyle:
            AutomaticTextEditorStyle().makeBody(configuration: configuration)
        case _ as PlainTextEditorStyle:
            PlainTextEditorStyle().makeBody(configuration: configuration)
        default:
            // Fallback to automatic
            AutomaticTextEditorStyle().makeBody(configuration: configuration)
        }
    }
}
#else
public struct AnyTextEditorStyle: SyntaxConvertible, Sendable {
    public init?(syntax: ModifierExpr) {
        return nil
    }
}

extension View {
    @MainActor
    func textEditorStyle(_ style: AnyTextEditorStyle) -> AnyView {
        AnyView(self)
    }
}
#endif

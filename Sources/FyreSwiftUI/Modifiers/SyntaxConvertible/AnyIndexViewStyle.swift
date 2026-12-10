import SwiftUI

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
public struct AnyIndexViewStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case page
        #if !os(watchOS)
        case pageAlwaysVisible
        case pageInteractive
        #endif
        case pageBackgroundNeverVisible
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        // Handle simple member access (e.g., `.page`)
        if case .member(let base, let name) = syntax,
           base == nil {
            switch name {
            case "page":
                self.style = .page
                return
            default:
                return nil
            }
        }

        // Handle function calls like `.page()`, `.page(backgroundDisplayMode: .always)`,
        // or `PageIndexViewStyle(backgroundDisplayMode: .never)`
        if case .call(let funcCall) = syntax {
            let isPageCall = funcCall.callee.memberName(allowingBases: []) == "page"
                || funcCall.isInitializerCall(for: "PageIndexViewStyle", allowImplicitInit: false)
            guard isPageCall else { return nil }

            if funcCall.arguments.isEmpty {
                self.style = .page
                return
            }

            guard funcCall.arguments.count == 1,
                  let backgroundMode = funcCall.argument(named: "backgroundDisplayMode"),
                  let modeName = backgroundMode.expression.memberName(
                      allowingBases: ["PageIndexViewStyle.BackgroundDisplayMode", "BackgroundDisplayMode"]
                  ) else {
                return nil
            }

            switch modeName {
            case "automatic":
                self.style = .page
                return
            #if !os(watchOS)
            case "always":
                self.style = .pageAlwaysVisible
                return
            case "interactive":
                self.style = .pageInteractive
                return
            #endif
            case "never":
                self.style = .pageBackgroundNeverVisible
                return
            default:
                return nil
            }
        }

        return nil
    }
}

@MainActor
private func _unboxIndexViewStyle(style: some IndexViewStyle, on view: some View) -> AnyView {
    AnyView(view.indexViewStyle(style))
}

extension View {
    @MainActor
    func indexViewStyle(_ style: AnyIndexViewStyle) -> AnyView {
        switch style.style {
        case .page:
            return _unboxIndexViewStyle(style: PageIndexViewStyle(), on: self)
        #if !os(watchOS)
        case .pageAlwaysVisible:
            return _unboxIndexViewStyle(style: PageIndexViewStyle(backgroundDisplayMode: .always), on: self)
        case .pageInteractive:
            return _unboxIndexViewStyle(style: PageIndexViewStyle(backgroundDisplayMode: .interactive), on: self)
        #endif
        case .pageBackgroundNeverVisible:
            return _unboxIndexViewStyle(style: PageIndexViewStyle(backgroundDisplayMode: .never), on: self)
        }
    }
}
#endif

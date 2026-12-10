import SwiftUI

#if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
public struct AnyIndexViewStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case page
        case pageAlwaysVisible
        case pageBackgroundNeverVisible
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax,
              base == nil else { return nil }

        switch name {
        case "page":
            self.style = .page
        default:
            return nil
        }
    }

    public init?(syntax: ModifierExpr, forceInit: Bool) {
        // Handle function calls like `.page(backgroundDisplayMode: .always)`
        if case .call(let funcCall) = syntax,
           case .member(let base, let methodName) = funcCall.callee,
           base == nil {
            switch methodName {
            case "page":
                // Check for backgroundDisplayMode argument
                if let backgroundMode = funcCall.argument(named: "backgroundDisplayMode"),
                   case .member(_, let modeName) = backgroundMode.expression {
                    switch modeName {
                    case "always":
                        self.style = .pageAlwaysVisible
                        return
                    case "never":
                        self.style = .pageBackgroundNeverVisible
                        return
                    default:
                        self.style = .page
                        return
                    }
                }
                self.style = .page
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
        case .pageAlwaysVisible:
            #if !os(watchOS)
            return _unboxIndexViewStyle(style: PageIndexViewStyle(backgroundDisplayMode: .always), on: self)
            #else
            return _unboxIndexViewStyle(style: PageIndexViewStyle(), on: self)
            #endif
        case .pageBackgroundNeverVisible:
            return _unboxIndexViewStyle(style: PageIndexViewStyle(backgroundDisplayMode: .never), on: self)
        }
    }
}
#endif

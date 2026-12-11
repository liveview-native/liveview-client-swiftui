import SwiftUI

public struct AnyTabViewStyle: SyntaxConvertible, Sendable {
    enum Style: Sendable {
        case automatic
        #if !os(macOS)
        case page
        #endif
        #if os(watchOS)
        case verticalPage
        #endif
        #if !os(watchOS)
        case sidebarAdaptable
        case tabBarOnly
        #endif
    }
    
    let style: Style
    
    public init?(syntax: ModifierExpr) {
        guard case .member(let base, let name) = syntax
        else { return nil }
        
        if base == nil {
            switch name {
            case "automatic":
                self.style = .automatic
            #if !os(macOS)
            case "page":
                self.style = .page
            #endif
            #if os(watchOS)
            case "verticalPage":
                self.style = .verticalPage
            #endif
            #if !os(watchOS)
            case "sidebarAdaptable":
                self.style = .sidebarAdaptable
            case "tabBarOnly":
                self.style = .tabBarOnly
            #endif
            default:
                return nil
            }
        } else {
            // FIXME: Handle base name
            return nil
        }
    }
    
}

@MainActor
func _unbox(style: some TabViewStyle, on view: some View) -> AnyView {
    AnyView(view.tabViewStyle(style))
}

extension View {
    @MainActor
    func tabViewStyle(_ style: AnyTabViewStyle) -> AnyView {
        switch style.style {
        case .automatic:
            return _unbox(style: .automatic, on: self)
        #if !os(macOS)
        case .page:
            return _unbox(style: .page, on: self)
        #endif
        #if os(watchOS)
        case .verticalPage:
            return _unbox(style: .verticalPage, on: self)
        #endif
        #if !os(watchOS)
        case .sidebarAdaptable:
            return _unbox(style: .sidebarAdaptable, on: self)
        case .tabBarOnly:
            return _unbox(style: .tabBarOnly, on: self)
        #endif
        }
    }
}

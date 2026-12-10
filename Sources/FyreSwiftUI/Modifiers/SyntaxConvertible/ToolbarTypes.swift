import SwiftUI

// MARK: - ToolbarPlacement

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension ToolbarPlacement: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Parse member access like .automatic, .navigationBar, .bottomBar, ToolbarPlacement.tabBar, etc.
        guard let name = syntax.memberName(allowingBase: "ToolbarPlacement") else {
            return nil
        }

        switch name {
        case "automatic":
            self = .automatic
        #if !os(macOS) && !os(tvOS)
        case "bottomBar":
            if #available(watchOS 10.0, *) {
                self = .bottomBar
            } else {
                return nil
            }
        #endif
        #if !os(macOS)
        case "navigationBar":
            self = .navigationBar
        #endif
        #if !os(macOS) && !os(watchOS)
        case "tabBar":
            self = .tabBar
        #endif
        default:
            return nil
        }
    }
}

// MARK: - ToolbarRole

@available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
extension ToolbarRole: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ToolbarRole") else {
            return nil
        }

        switch name {
        case "automatic":
            self = .automatic
        #if !os(macOS)
        case "navigationStack":
            self = .navigationStack
        #endif
        #if os(iOS) || os(visionOS)
        case "browser":
            self = .browser
        #endif
        #if !os(tvOS) && !os(watchOS)
        case "editor":
            self = .editor
        #endif
        default:
            return nil
        }
    }
}

// MARK: - ToolbarTitleDisplayMode

@available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *)
extension ToolbarTitleDisplayMode: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ToolbarTitleDisplayMode") else {
            return nil
        }

        switch name {
        case "automatic":
            self = .automatic
        case "inline":
            self = .inline
        #if !os(tvOS) && !os(watchOS)
        case "inlineLarge":
            self = .inlineLarge
        #endif
        #if !os(macOS) && !os(tvOS)
        case "large":
            self = .large
        #endif
        default:
            return nil
        }
    }
}

// MARK: - Visibility

extension Visibility: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Visibility") else {
            return nil
        }

        switch name {
        case "automatic":
            self = .automatic
        case "visible":
            self = .visible
        case "hidden":
            self = .hidden
        default:
            return nil
        }
    }
}

// MARK: - ContentToolbarPlacement

@available(iOS 18.4, macOS 15.4, tvOS 18.4, watchOS 11.4, visionOS 2.4, *)
extension ContentToolbarPlacement: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        #if os(iOS) || os(visionOS)
        if let name = syntax.memberName(allowingBase: "ContentToolbarPlacement") {
            switch name {
            case "tabViewSidebar":
                self = .tabViewSidebar
                return
            default:
                return nil
            }
        }
        #endif
        return nil
    }
}

// MARK: - ColorScheme

extension ColorScheme: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ColorScheme") else {
            return nil
        }

        switch name {
        case "light":
            self = .light
        case "dark":
            self = .dark
        default:
            return nil
        }
    }
}

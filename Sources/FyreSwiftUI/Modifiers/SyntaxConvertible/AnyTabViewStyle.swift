import SwiftUI

public struct AnyTabViewStyle: SyntaxConvertible, Sendable, Equatable {
    public enum PageIndexDisplayMode: String, Sendable, Equatable {
        case automatic
        case always
        case never
    }

    enum Style: Sendable, Equatable {
        case automatic
        case page(indexDisplayMode: PageIndexDisplayMode?)
        case verticalPage
        case sidebarAdaptable
        case tabBarOnly
        case grouped
    }

    let style: Style

    public init?(syntax: ModifierExpr) {
        switch syntax {
        case .member:
            guard let parsed = Self.parseMember(syntax) else {
                return nil
            }
            self.style = parsed

        case .call(let call):
            guard let parsed = Self.parseCall(call) else {
                return nil
            }
            self.style = parsed

        default:
            return nil
        }
    }

    private static func parseMember(_ syntax: ModifierExpr) -> Style? {
        if syntax.memberName(allowingBases: ["TabViewStyle", "DefaultTabViewStyle", "AutomaticTabViewStyle"]) == "automatic" {
            return .automatic
        }
        if syntax.memberName(allowingBases: ["TabViewStyle", "PageTabViewStyle"]) == "page" {
            return .page(indexDisplayMode: nil)
        }
        if syntax.memberName(allowingBases: ["TabViewStyle", "VerticalPageTabViewStyle"]) == "verticalPage" {
            return .verticalPage
        }
        if syntax.memberName(allowingBases: ["TabViewStyle", "SidebarAdaptableTabViewStyle"]) == "sidebarAdaptable" {
            return .sidebarAdaptable
        }
        if syntax.memberName(allowingBases: ["TabViewStyle", "TabBarOnlyTabViewStyle"]) == "tabBarOnly" {
            return .tabBarOnly
        }
        if syntax.memberName(allowingBases: ["TabViewStyle", "GroupedTabViewStyle"]) == "grouped" {
            return .grouped
        }
        return nil
    }

    private static func parseCall(_ call: ModifierCall) -> Style? {
        if call.isInitializerCall(for: ["DefaultTabViewStyle", "AutomaticTabViewStyle"], allowImplicitInit: false) {
            return call.arguments.isEmpty ? .automatic : nil
        }
        if call.isInitializerCall(for: "SidebarAdaptableTabViewStyle", allowImplicitInit: false) {
            return call.arguments.isEmpty ? .sidebarAdaptable : nil
        }
        if call.isInitializerCall(for: "TabBarOnlyTabViewStyle", allowImplicitInit: false) {
            return call.arguments.isEmpty ? .tabBarOnly : nil
        }
        if call.isInitializerCall(for: "VerticalPageTabViewStyle", allowImplicitInit: false) {
            return call.arguments.isEmpty ? .verticalPage : nil
        }
        if call.isInitializerCall(for: "GroupedTabViewStyle", allowImplicitInit: false) {
            return call.arguments.isEmpty ? .grouped : nil
        }
        if call.isInitializerCall(for: "PageTabViewStyle", allowImplicitInit: false) {
            return parsePageCallArguments(call)
        }
        if call.callee.memberName(allowingBases: ["TabViewStyle", "PageTabViewStyle"]) == "page" {
            return parsePageCallArguments(call)
        }
        return nil
    }

    private static func parsePageCallArguments(_ call: ModifierCall) -> Style? {
        if call.arguments.isEmpty {
            return .page(indexDisplayMode: nil)
        }
        guard call.arguments.count == 1,
              let modeArg = call.argument(named: "indexDisplayMode"),
              let modeName = modeArg.expression.memberName(
                  allowingBases: ["PageTabViewStyle.IndexDisplayMode", "IndexDisplayMode"]
              ),
              let mode = PageIndexDisplayMode(rawValue: modeName)
        else {
            return nil
        }
        return .page(indexDisplayMode: mode)
    }
}

@MainActor
private func _unbox(style: some TabViewStyle, on view: some View) -> AnyView {
    AnyView(view.tabViewStyle(style))
}

extension View {
    @MainActor
    func tabViewStyle(_ style: AnyTabViewStyle) -> AnyView {
        switch style.style {
        case .automatic:
            return _unbox(style: .automatic, on: self)
        case .page(let indexDisplayMode):
            #if !os(macOS)
            switch indexDisplayMode {
            case .none:
                return _unbox(style: .page, on: self)
            case .automatic:
                return _unbox(style: .page(indexDisplayMode: .automatic), on: self)
            case .always:
                return _unbox(style: .page(indexDisplayMode: .always), on: self)
            case .never:
                return _unbox(style: .page(indexDisplayMode: .never), on: self)
            }
            #else
            _ = indexDisplayMode
            return _unbox(style: .automatic, on: self)
            #endif
        case .verticalPage:
            #if os(watchOS)
            return _unbox(style: .verticalPage, on: self)
            #else
            return _unbox(style: .automatic, on: self)
            #endif
        case .sidebarAdaptable:
            #if !os(watchOS)
            return _unbox(style: .sidebarAdaptable, on: self)
            #else
            return _unbox(style: .automatic, on: self)
            #endif
        case .tabBarOnly:
            #if !os(watchOS)
            return _unbox(style: .tabBarOnly, on: self)
            #else
            return _unbox(style: .automatic, on: self)
            #endif
        case .grouped:
            #if os(macOS)
            return _unbox(style: .grouped, on: self)
            #else
            return _unbox(style: .automatic, on: self)
            #endif
        }
    }
}

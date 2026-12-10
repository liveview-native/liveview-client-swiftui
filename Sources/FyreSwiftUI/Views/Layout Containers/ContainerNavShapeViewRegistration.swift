//
//  ContainerNavShapeViewRegistration.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

extension FyreElementRegistry {
    func registerBuiltInContainerNavShapeViews() {
        registerView("VStack") { VStack(node: $0) }
        registerView("HStack") { HStack(node: $0) }
        registerView("ZStack") { ZStack(node: $0) }
        registerView("LazyVStack") { LazyVStack(node: $0) }
        registerView("LazyHStack") { LazyHStack(node: $0) }
        registerView("LazyVGrid") { LazyVGrid(node: $0) }
        registerView("LazyHGrid") { LazyHGrid(node: $0) }
        registerView("Grid") { Grid(node: $0) }
        registerView("GridRow") { GridRow(node: $0) }
        registerView("List") { List(node: $0) }
        registerView("Section") { Section(node: $0) }
        registerView("Table") { Table(node: $0) }
        registerView("TableColumn") { _ in EmptyView() }
        registerView("TableRow") { _ in EmptyView() }
        registerView("Form") { Form(node: $0) }
        registerView("LabeledContent") { LabeledContent(node: $0) }
        registerView("ControlGroup") { ControlGroup(node: $0) }
        registerView("DisclosureGroup") { DisclosureGroup(node: $0) }
        registerView("Group") { Group(node: $0) }
        registerView("GroupBox") { GroupBox(node: $0) }
        registerView("ScrollView") { ScrollView(node: $0) }
        registerView("Spacer") { Spacer(node: $0) }
        registerView("Divider") { _ in SwiftUI.Divider() }
        registerView("ViewThatFits") { ViewThatFits(node: $0) }
        registerView("TabView") { TabView(node: $0) }
        registerView("NavigationStack") { NavigationStack(node: $0) }
        registerView("NavigationSplitView") { NavigationSplitView(node: $0) }
        registerView("NavigationLink") { NavigationLink(node: $0) }
        #if os(macOS)
        registerView("HSplitView") { HSplitView(node: $0) }
        registerView("VSplitView") { VSplitView(node: $0) }
        #endif
        registerView("Color") { ColorView(node: $0) }
        registerView("NamespaceContext") { NamespaceContext(node: $0) }
        registerView("Rectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("RoundedRectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Circle", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Capsule", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("Ellipse", contextSpecificModifiers: true) { ShapeView(node: $0) }
        registerView("UnevenRoundedRectangle", contextSpecificModifiers: true) { ShapeView(node: $0) }
    }
}

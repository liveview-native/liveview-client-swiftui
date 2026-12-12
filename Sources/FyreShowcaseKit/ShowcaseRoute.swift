import Foundation
import SwiftUI

/// Logical sidebar / catalog groupings for the Fyre SwiftUI Showcase.
public enum ShowcaseSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case gettingStarted = "Getting Started"
    case controlsAndInput = "Controls & Input"
    case layoutAndCollections = "Layout & Collections"
    case drawingAndMedia = "Drawing & Media"
    case navigationAndRuntime = "Navigation & Runtime"

    public var id: String { rawValue }

    public var routes: [ShowcaseRoute] {
        ShowcaseRoute.allCases.filter { $0.section == self }
    }
}

/// All interactive VML showcase screens demonstrating Fyre-SwiftUI capabilities.
public enum ShowcaseRoute: String, CaseIterable, Identifiable, Hashable, Sendable {
    case counter = "/counter"
    case deviceNative = "/device-native"
    case typography = "/typography"
    case vssStylesheets = "/vss"
    case buttonsAndMenus = "/buttons"
    case forms = "/forms"
    case indicators = "/indicators"
    case layoutAndGrids = "/layout"
    case collections = "/collections"
    case graphicsAndEffects = "/graphics"
    case animations = "/animations"
    case imagesAndSymbols = "/media"
    case navigation = "/navigation"
    case lifecycleAndPWA = "/lifecycle"
    case resiliencyLab = "/resiliency"
    case benchmark = "/benchmark"

    public var id: String { rawValue }

    public var section: ShowcaseSection {
        switch self {
        case .counter, .deviceNative, .typography, .vssStylesheets:
            return .gettingStarted
        case .buttonsAndMenus, .forms, .indicators:
            return .controlsAndInput
        case .layoutAndGrids, .collections:
            return .layoutAndCollections
        case .graphicsAndEffects, .animations, .imagesAndSymbols:
            return .drawingAndMedia
        case .navigation, .lifecycleAndPWA, .resiliencyLab, .benchmark:
            return .navigationAndRuntime
        }
    }

    public var title: String {
        switch self {
        case .counter:
            return "Counter & Live Diffs"
        case .deviceNative:
            return "Device Native"
        case .typography:
            return "Typography & Text"
        case .vssStylesheets:
            return "View Style Sheets (VSS)"
        case .buttonsAndMenus:
            return "Buttons, Menus & Links"
        case .forms:
            return "Form Controls"
        case .indicators:
            return "Indicators & States"
        case .layoutAndGrids:
            return "Stacks, Grids & Adaptive"
        case .collections:
            return "Lists, Disclosures & Table"
        case .graphicsAndEffects:
            return "Shapes, Colors & Effects"
        case .animations:
            return "Animations & Motion"
        case .imagesAndSymbols:
            return "Images & SF Symbols"
        case .navigation:
            return "Navigation & Sheets"
        case .lifecycleAndPWA:
            return "Lifecycle & PWA"
        case .resiliencyLab:
            return "Resiliency & Diagnostics"
        case .benchmark:
            return "Live Burst Benchmark"
        }
    }

    public var subtitle: String {
        switch self {
        case .counter:
            return "Atomic RenderOp diffs without tree re-parsing"
        case .deviceNative:
            return "RFC 9110 Accept: text/swiftui+vml negotiation & device views"
        case .typography:
            return "Type scale, weights, designs, Markdown & formatters"
        case .vssStylesheets:
            return "@layer, @media, @supports, & nesting, var() & attr()"
        case .buttonsAndMenus:
            return "Styles, roles, sizes, ControlGroup, Menu & ShareLink"
        case .forms:
            return "Two-way FyreControlState across 9 native controls"
        case .indicators:
            return "ProgressView, Gauges & ContentUnavailableView"
        case .layoutAndGrids:
            return "HStack, VStack, ZStack, Grid, LazyVGrid & ViewThatFits"
        case .collections:
            return "List, DisclosureGroup, GroupBox, Table & live filtering"
        case .graphicsAndEffects:
            return "Shapes, trim/stroke, materials, transforms & filters"
        case .animations:
            return "Matched geometry, spring curves, KeyframeAnimator & PhaseAnimator"
        case .imagesAndSymbols:
            return "SF Symbol modes, live variableValue & AsyncImage"
        case .navigation:
            return "NavigationStack push/pop, sheets, TabView & dialogs"
        case .lifecycleAndPWA:
            return "VML <head> templates, offline cache & error recovery"
        case .resiliencyLab:
            return "Inject bad tags, modifiers, NaN & throws safely"
        case .benchmark:
            return "200-op RenderCommit burst latency & p50/p95 HUD"
        }
    }

    public var systemImage: String {
        switch self {
        case .counter:
            return "plus.forwardslash.minus"
        case .deviceNative:
            #if os(visionOS)
            return "visionpro"
            #elseif os(macOS)
            return "laptopcomputer"
            #elseif os(tvOS)
            return "appletv"
            #elseif os(watchOS)
            return "applewatch"
            #else
            return "iphone"
            #endif
        case .typography:
            return "textformat"
        case .vssStylesheets:
            return "paintbrush.pointed"
        case .buttonsAndMenus:
            return "cursorarrow.click.2"
        case .forms:
            return "slider.horizontal.3"
        case .indicators:
            return "gauge.with.dots.needle.50percent"
        case .layoutAndGrids:
            return "square.grid.2x2"
        case .collections:
            return "list.bullet.indent"
        case .graphicsAndEffects:
            return "sparkles.rectangle.stack"
        case .animations:
            return "wand.and.stars"
        case .imagesAndSymbols:
            return "photo.on.rectangle.angled"
        case .navigation:
            return "rectangle.stack"
        case .lifecycleAndPWA:
            return "antenna.radiowaves.left.and.right"
        case .resiliencyLab:
            return "shield.checkered"
        case .benchmark:
            return "bolt.fill"
        }
    }

    public var tintColor: Color {
        switch self {
        case .counter: return .blue
        case .deviceNative: return .mint
        case .typography: return .purple
        case .vssStylesheets: return .indigo
        case .buttonsAndMenus: return .cyan
        case .forms: return .indigo
        case .indicators: return .green
        case .layoutAndGrids: return .mint
        case .collections: return .brown
        case .graphicsAndEffects: return .pink
        case .animations: return .indigo
        case .imagesAndSymbols: return .orange
        case .navigation: return .teal
        case .lifecycleAndPWA: return .purple
        case .resiliencyLab: return .red
        case .benchmark: return .yellow
        }
    }

    /// Concise 1–2 word label sized for Apple Watch navigation headers and platter rows.
    public var watchTitle: String {
        switch self {
        case .counter: return "Counter"
        case .deviceNative: return "Device Native"
        case .typography: return "Typography"
        case .vssStylesheets: return "VSS Styles"
        case .buttonsAndMenus: return "Buttons"
        case .forms: return "Forms"
        case .indicators: return "Indicators"
        case .layoutAndGrids: return "Layout"
        case .collections: return "Collections"
        case .graphicsAndEffects: return "Shapes & FX"
        case .animations: return "Motion"
        case .imagesAndSymbols: return "SF Symbols"
        case .navigation: return "Navigation"
        case .lifecycleAndPWA: return "Lifecycle"
        case .resiliencyLab: return "Resiliency"
        case .benchmark: return "Benchmark"
        }
    }

    public var url: URL {
        ShowcaseFixtures.previewURL(path: rawValue)
    }
}

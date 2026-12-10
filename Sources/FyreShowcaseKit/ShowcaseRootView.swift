import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif
import FyreBridge
import FyreSwiftUI

/// Adaptive multiplatform root view for the Fyre SwiftUI Showcase across
/// **iPhone, iPad, Mac, Apple Vision Pro, Apple TV, and Apple Watch**.
///
/// - **macOS, iPadOS & visionOS (regular width):** Categorized `NavigationSplitView` sidebar,
///   toolbar controls, live status bar, and an `.inspector` attached *outside* the split view
///   (preserving `NavigationStack` pop-to-root behavior on macOS).
/// - **iPhone (compact width):** Full-bleed `FyreView` with no outer `NavigationStack`
///   (preventing nested stack conflicts on `/navigation`), paired with a top demo-switcher bar,
///   searchable catalog sheet, and VML source sheet.
/// - **tvOS (Apple TV):** Focus-friendly `NavigationSplitView` + VML source sheet.
/// - **watchOS (Apple Watch):** Wrist-first full-bleed `FyreView` with compact demo picker sheet
///   and Digital Crown scrolling (zero nested `NavigationStack`).
@MainActor
public struct ShowcaseRootView: View {
    @State private var controller: ShowcaseController
    @State private var showVMLInspector: Bool = false
    @State private var showCatalogSheet: Bool = false
    @State private var searchText: String = ""

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    public init() {
        _controller = State(initialValue: ShowcaseController())
    }

    public init(controller: ShowcaseController) {
        _controller = State(initialValue: controller)
    }

    public var body: some View {
        Group {
            #if os(watchOS)
            watchShell
            #elseif os(tvOS)
            tvShell
            #elseif os(iOS)
            if horizontalSizeClass == .compact {
                compactPhoneShell
            } else {
                regularSplitShell
            }
            #else
            regularSplitShell
            #endif
        }
        .environment(controller.engine)
        .environment(controller.engine.modifierParser)
        .environment(\.fyreContext, FyreRenderContext(session: nil, engine: controller.engine))
        .task {
            await controller.ensureStartedAndOpenAll()
        }
        .onChange(of: controller.selectedRoute) { _, newRoute in
            if controller.sessionsByRoute[newRoute] == nil {
                Task {
                    await controller.ensureStartedAndOpen(newRoute)
                }
            }
        }
    }

    // MARK: - Regular Width Shell (macOS, iPadOS, visionOS)

    #if os(macOS) || os(iOS) || os(visionOS)
    private var regularSplitShell: some View {
        let splitView = NavigationSplitView {
            sidebarContent
        } detail: {
            ShowcaseRouteDetailView(
                route: controller.selectedRoute,
                controller: controller,
                showVMLInspector: $showVMLInspector,
                includeNavigationToolbar: true
            )
        }

        #if os(macOS) || os(iOS)
        // IMPORTANT: Attach .inspector OUTSIDE NavigationSplitView so macOS
        // NavigationStack path.removeAll() (Pop to Root) is never swallowed.
        return splitView
            .inspector(isPresented: $showVMLInspector) {
                VMLSourceInspectorView(
                    route: controller.selectedRoute,
                    controller: controller,
                    onDismiss: nil
                )
                .inspectorColumnWidth(min: 320, ideal: 420, max: 600)
            }
        #else
        return splitView
            .sheet(isPresented: $showVMLInspector) {
                VMLSourceInspectorView(
                    route: controller.selectedRoute,
                    controller: controller,
                    onDismiss: { showVMLInspector = false }
                )
                .frame(minWidth: 460, minHeight: 540)
            }
        #endif
    }

    private var sidebarSelection: Binding<ShowcaseRoute?> {
        Binding(
            get: { controller.selectedRoute },
            set: { newRoute in
                if let newRoute {
                    controller.selectedRoute = newRoute
                }
            }
        )
    }

    private var filteredSections: [(section: ShowcaseSection, routes: [ShowcaseRoute])] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ShowcaseSection.allCases.compactMap { section in
            let matches = section.routes.filter { route in
                guard !query.isEmpty else { return true }
                return route.title.lowercased().contains(query)
                    || route.subtitle.lowercased().contains(query)
                    || route.rawValue.lowercased().contains(query)
            }
            return matches.isEmpty ? nil : (section, matches)
        }
    }

    private var sidebarContent: some View {
        List(selection: sidebarSelection) {
            ForEach(filteredSections, id: \.section) { group in
                Section(group.section.rawValue) {
                    ForEach(group.routes) { route in
                        Label {
                            Text(route.title)
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: route.systemImage)
                                .foregroundStyle(route.tintColor)
                        }
                        .tag(route)
                    }
                }
            }

            Section("Runtime") {
                LabeledContent("Host") {
                    Text("LocalVMLMock")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Views") {
                    Text("\(controller.engine.registry.registeredViewCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Modifiers") {
                    Text("\(controller.engine.registry.registeredViewModifierNamesCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Screens") {
                    Text("\(ShowcaseRoute.allCases.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $searchText, placement: .sidebar, prompt: "Filter demos")
        .navigationTitle("Fyre Showcase")
        .navigationSplitViewColumnWidth(min: 225, ideal: 250, max: 310)
    }
    #endif

    // MARK: - Compact Width Shell (iPhone)

    #if os(iOS)
    private var compactPhoneShell: some View {
        let route = controller.selectedRoute
        let session = controller.sessionsByRoute[route]

        return VStack(spacing: 0) {
            compactHeaderBar(route: route, session: session)
            Divider()

            ShowcaseRouteDetailView(
                route: route,
                controller: controller,
                showVMLInspector: $showVMLInspector,
                includeNavigationToolbar: false
            )
        }
        .sheet(isPresented: $showCatalogSheet) {
            ShowcaseCatalogSheet(
                selectedRoute: $controller.selectedRoute,
                engine: controller.engine,
                onDismiss: { showCatalogSheet = false }
            )
        }
        .sheet(isPresented: $showVMLInspector) {
            VMLSourceInspectorView(
                route: route,
                controller: controller,
                onDismiss: { showVMLInspector = false }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private func compactHeaderBar(route: ShowcaseRoute, session: FyreTabSession?) -> some View {
        HStack(spacing: 8) {
            if let session, session.navigation.path.count > 0 {
                Button {
                    session.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .background(.quinary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Go Back")
            }

            Button {
                showCatalogSheet = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: route.systemImage)
                        .foregroundStyle(route.tintColor)
                        .font(.subheadline.weight(.semibold))
                    Text(route.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(.quinary, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose Showcase Demo")

            Spacer(minLength: 4)

            if route == .benchmark, let session {
                Button {
                    Task {
                        await controller.runBenchmarkBursts(
                            count: 1,
                            tabID: session.id,
                            session: session
                        )
                    }
                } label: {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(.orange)
                        .frame(width: 30, height: 30)
                        .background(.quinary, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(controller.isRunningBenchmark)
                .accessibilityLabel("Run Benchmark Burst")
            }

            Button {
                controller.reloadActiveRoute()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
                    .frame(width: 30, height: 30)
                    .background(.quinary, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(session == nil)
            .accessibilityLabel("Reload Demo")

            Button {
                showVMLInspector = true
            } label: {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.caption.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(.quinary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View VML Source")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
    #endif

    // MARK: - Apple TV Shell (tvOS)

    #if os(tvOS)
    private var tvShell: some View {
        NavigationSplitView {
            List {
                ForEach(ShowcaseSection.allCases) { section in
                    Section(section.rawValue) {
                        ForEach(section.routes) { route in
                            Button {
                                controller.selectedRoute = route
                            } label: {
                                HStack {
                                    Label {
                                        Text(route.title)
                                    } icon: {
                                        Image(systemName: route.systemImage)
                                            .foregroundStyle(route.tintColor)
                                    }
                                    Spacer()
                                    if route == controller.selectedRoute {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Fyre Showcase")
        } detail: {
            ShowcaseRouteDetailView(
                route: controller.selectedRoute,
                controller: controller,
                showVMLInspector: $showVMLInspector,
                includeNavigationToolbar: true
            )
        }
        .sheet(isPresented: $showVMLInspector) {
            VMLSourceInspectorView(
                route: controller.selectedRoute,
                controller: controller,
                onDismiss: { showVMLInspector = false }
            )
        }
    }
    #endif

    // MARK: - Apple Watch Shell (watchOS)

    #if os(watchOS)
    private var watchShell: some View {
        let route = controller.selectedRoute
        let session = controller.sessionsByRoute[route]

        return VStack(spacing: 4) {
            HStack(spacing: 6) {
                if let session, session.navigation.path.count > 0 {
                    Button {
                        session.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Button {
                    showCatalogSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: route.systemImage)
                            .foregroundStyle(route.tintColor)
                        Text(route.title)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    controller.reloadActiveRoute()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(session == nil)
            }
            .padding(.horizontal, 4)

            if let session {
                FyreView(session: session)
                    .id(session.id)
            } else if let error = controller.startupError {
                ContentUnavailableView(
                    "Error",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                ProgressView()
            }
        }
        .sheet(isPresented: $showCatalogSheet) {
            List {
                ForEach(ShowcaseSection.allCases) { section in
                    Section(section.rawValue) {
                        ForEach(section.routes) { item in
                            Button {
                                controller.selectedRoute = item
                                showCatalogSheet = false
                            } label: {
                                HStack {
                                    Image(systemName: item.systemImage)
                                        .foregroundStyle(item.tintColor)
                                    Text(item.title)
                                        .lineLimit(1)
                                    Spacer()
                                    if item == controller.selectedRoute {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    #endif
}

// MARK: - Compact iPhone Demo Catalog Sheet

#if os(iOS)
private struct ShowcaseCatalogSheet: View {
    @Binding var selectedRoute: ShowcaseRoute
    let engine: FyreEngine
    let onDismiss: () -> Void

    @State private var searchText: String = ""

    private var filteredSections: [(section: ShowcaseSection, routes: [ShowcaseRoute])] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ShowcaseSection.allCases.compactMap { section in
            let matches = section.routes.filter { route in
                guard !query.isEmpty else { return true }
                return route.title.lowercased().contains(query)
                    || route.subtitle.lowercased().contains(query)
                    || route.rawValue.lowercased().contains(query)
            }
            return matches.isEmpty ? nil : (section, matches)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredSections, id: \.section) { group in
                    Section(group.section.rawValue) {
                        ForEach(group.routes) { route in
                            Button {
                                selectedRoute = route
                                onDismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: route.systemImage)
                                        .font(.title3)
                                        .foregroundStyle(route.tintColor)
                                        .frame(width: 30, height: 30)
                                        .background(route.tintColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(route.title)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text(route.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }

                                    Spacer(minLength: 8)

                                    if route == selectedRoute {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.tint)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("Fyre Runtime") {
                    LabeledContent("Registered Views", value: "\(engine.registry.registeredViewCount)")
                    LabeledContent("Registered Modifiers", value: "\(engine.registry.registeredViewModifierNamesCount)")
                    LabeledContent("Host Transport", value: "LocalVMLMockHost")
                }
            }
            .searchable(text: $searchText, prompt: "Search 12 SwiftUI demos")
            .navigationTitle("Fyre Showcase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDismiss()
                    }
                }
            }
        }
    }
}
#endif

// MARK: - Detail Container, VML Inspector & Live Status Bar

#if !os(watchOS)
private struct ShowcaseRouteDetailView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController
    @Binding var showVMLInspector: Bool
    let includeNavigationToolbar: Bool

    var body: some View {
        let session = controller.sessionsByRoute[route]

        let base = VStack(spacing: 0) {
            contentArea(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                #if os(macOS)
                .background(Color(nsColor: .windowBackgroundColor))
                #endif

            Divider()

            LiveStatusBar(
                route: route,
                session: session,
                controller: controller
            )
        }

        if includeNavigationToolbar {
            base
                .navigationTitle(route.title)
                #if os(macOS)
                .navigationSubtitle(session?.navigation.path.last?.url.path ?? route.rawValue)
                #endif
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        if let session, session.navigation.path.count > 0 {
                            Button {
                                session.goBack()
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                            }
                        }
                    }

                    if route == .benchmark, let session {
                        ToolbarItem(placement: .automatic) {
                            Button {
                                Task {
                                    await controller.runBenchmarkBursts(
                                        count: 1,
                                        tabID: session.id,
                                        session: session
                                    )
                                }
                            } label: {
                                Label("Run Burst", systemImage: "bolt.fill")
                            }
                            .disabled(controller.isRunningBenchmark)
                        }
                    }

                    ToolbarItem(placement: .automatic) {
                        Button {
                            controller.reloadActiveRoute()
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        .disabled(session == nil)
                    }

                    ToolbarItem(placement: .automatic) {
                        Button {
                            showVMLInspector.toggle()
                        } label: {
                            Label("VML Source", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        #if os(macOS)
                        .help("Toggle live VML source inspector")
                        #endif
                    }
                }
        } else {
            base
        }
    }

    @ViewBuilder
    private func contentArea(session: FyreTabSession?) -> some View {
        if let session {
            FyreView(session: session)
                .id(session.id)
        } else if let error = controller.startupError {
            ContentUnavailableView(
                "Showcase Engine Error",
                systemImage: "exclamationmark.triangle",
                description: Text(error)
            )
        } else {
            VStack(spacing: 10) {
                ProgressView()
                Text("Loading \(route.rawValue)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct VMLSourceInspectorView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController
    let onDismiss: (() -> Void)?

    @State private var copied: Bool = false

    private var activePath: String {
        let session = controller.sessionsByRoute[route]
        return session?.navigation.activeSheet?.url.path
            ?? session?.navigation.path.last?.url.path
            ?? session?.navigation.rootEntry?.url.path
            ?? route.rawValue
    }

    private var sourceText: String {
        controller.vmlSource(for: route)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("VML Source")
                        .font(.headline)
                    Text(activePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                #if os(macOS) || os(iOS) || os(visionOS)
                Button {
                    copySource(sourceText)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                #endif

                if let onDismiss {
                    Button("Done") {
                        onDismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    #if !os(tvOS)
                    .controlSize(.small)
                    #endif
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView([.vertical, .horizontal]) {
                Text(sourceText)
                    .font(.system(size: 11.5, design: .monospaced))
                    #if os(macOS) || os(iOS) || os(visionOS)
                    .textSelection(.enabled)
                    #endif
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        }
    }

    #if os(macOS) || os(iOS) || os(visionOS)
    private func copySource(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS) || os(visionOS)
        UIPasteboard.general.string = text
        #endif
    }
    #endif
}

private struct LiveStatusBar: View {
    let route: ShowcaseRoute
    let session: FyreTabSession?
    let controller: ShowcaseController

    @State private var trackedGeometryCount: Int = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        let lastSequence = session?.store.lastSequence ?? 0
        let nodeCount = session?.store.nodeCount ?? 0
        let navPathCount = session?.navigation.path.count ?? 0
        let hasActiveSheet = session?.navigation.activeSheet != nil

        HStack(spacing: isCompact ? 8 : 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(session != nil ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(
                    isCompact
                        ? (session?.navigation.path.last?.url.path ?? route.rawValue)
                        : "fyre://showcase\(session?.navigation.path.last?.url.path ?? route.rawValue)"
                )
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            HStack(spacing: isCompact ? 8 : 12) {
                statusReadout(label: "nodes", value: "\(nodeCount)")

                if !isCompact {
                    statusDivider
                    statusReadout(label: "boxes", value: "\(trackedGeometryCount)")
                }

                if navPathCount > 0 || hasActiveSheet {
                    statusDivider
                    statusReadout(
                        label: "stack",
                        value: hasActiveSheet ? "\(navPathCount)+sheet" : "\(navPathCount)"
                    )
                }

                statusDivider
                statusReadout(label: "commit", value: formatMilliseconds(controller.latestCommitLatencyMs))

                if !isCompact && (route == .benchmark || !controller.benchmarkSamplesMs.isEmpty) {
                    statusDivider
                    statusReadout(label: "p50", value: formatMilliseconds(controller.benchmarkP50Ms))
                    statusReadout(label: "p95", value: formatMilliseconds(controller.benchmarkP95Ms))
                }
            }
        }
        .padding(.horizontal, isCompact ? 12 : 14)
        .padding(.vertical, 6)
        #if os(tvOS)
        .background(.ultraThinMaterial)
        #else
        .background(.bar)
        #endif
        .onChange(of: lastSequence) { _, _ in
            refreshGeometryCount()
        }
        .onChange(of: navPathCount) { _, _ in
            refreshGeometryCount()
        }
        .task(id: session?.id) {
            refreshGeometryCount()
            try? await Task.sleep(for: .milliseconds(80))
            refreshGeometryCount()
        }
    }

    private var statusDivider: some View {
        Divider()
            .frame(height: 11)
    }

    private func refreshGeometryCount() {
        trackedGeometryCount = session?.geometry.trackedNodeCount ?? 0
    }

    private func formatMilliseconds(_ ms: Double?) -> String {
        guard let ms else { return "--" }
        return String(format: "%.2f ms", ms)
    }

    private func statusReadout(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
#endif

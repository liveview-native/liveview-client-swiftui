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
#if os(iOS)
private enum CompactSheet: String, Identifiable {
    case catalog
    case inspector

    var id: String { rawValue }
}
#endif

@MainActor
public struct ShowcaseRootView: View {
    @State private var controller: ShowcaseController
    @State private var showVMLInspector: Bool = false
    @State private var searchText: String = ""
    #if os(iOS)
    @State private var activeCompactSheet: CompactSheet?
    #endif
    #if os(tvOS)
    @FocusState private var focusedTVRoute: ShowcaseRoute?
    #endif
    #if os(watchOS)
    @State private var watchPath: [ShowcaseRoute]
    @State private var showWatchNavigationDemo: Bool
    #endif

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    public init() {
        self.init(controller: ShowcaseController())
    }

    public init(controller: ShowcaseController) {
        _controller = State(initialValue: controller)
        #if os(watchOS)
        let presentation = Self.initialWatchPresentation(for: controller)
        _watchPath = State(initialValue: presentation.path)
        _showWatchNavigationDemo = State(initialValue: presentation.showNavigationModal)
        #endif
    }

    #if os(watchOS)
    private static func initialWatchPresentation(
        for controller: ShowcaseController
    ) -> (path: [ShowcaseRoute], showNavigationModal: Bool) {
        let initialRoute: ShowcaseRoute?
        if controller.selectedRoute != .counter {
            initialRoute = controller.selectedRoute
        } else if let launchRoute = ShowcaseController.routeFromLaunchArguments() {
            initialRoute = launchRoute
        } else {
            initialRoute = nil
        }

        switch initialRoute {
        case .navigation:
            return ([], true)
        case let route?:
            return ([route], false)
        case nil:
            return ([], false)
        }
    }
    #endif

    public var body: some View {
        ZStack {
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
        #if os(macOS) || os(iOS) || os(visionOS)
        .onDisappear {
            Task { @MainActor in
                await controller.shutdown()
            }
        }
        #endif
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
        let compactInspectorBinding = Binding<Bool>(
            get: { activeCompactSheet == .inspector },
            set: { isPresented in
                if isPresented {
                    activeCompactSheet = .inspector
                } else if activeCompactSheet == .inspector {
                    activeCompactSheet = nil
                }
            }
        )

        return VStack(spacing: 0) {
            compactHeaderBar(route: route, session: session)
            Divider()

            ShowcaseRouteDetailView(
                route: route,
                controller: controller,
                showVMLInspector: compactInspectorBinding,
                includeNavigationToolbar: false
            )
        }
        .sheet(item: $activeCompactSheet) { sheet in
            switch sheet {
            case .catalog:
                ShowcaseCatalogSheet(
                    selectedRoute: $controller.selectedRoute,
                    engine: controller.engine,
                    onDismiss: { activeCompactSheet = nil }
                )
            case .inspector:
                VMLSourceInspectorView(
                    route: controller.selectedRoute,
                    controller: controller,
                    onDismiss: { activeCompactSheet = nil }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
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
                activeCompactSheet = .catalog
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
                activeCompactSheet = .inspector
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

    // MARK: - Apple TV Shell (tvOS 10-Foot Living-Room UI)

    #if os(tvOS)
    private var tvShell: some View {
        let route = controller.selectedRoute
        let session = controller.sessionsByRoute[route]

        return HStack(spacing: 0) {
            // Persistent frosted-glass sidebar rail so all 12 demos are always visible
            // and Siri Remote Left/Right moves cleanly between sidebar & stage.
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "flame.fill")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.orange)
                        .frame(width: 46, height: 46)
                        .background(.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fyre Showcase")
                            .font(.headline)
                        Text("12 SwiftUI VML Demos")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 42)
                .padding(.bottom, 20)

                ScrollViewReader { proxy in
                    List {
                        ForEach(ShowcaseSection.allCases) { section in
                            Section(section.rawValue) {
                                ForEach(section.routes) { item in
                                    Button {
                                        controller.selectedRoute = item
                                    } label: {
                                        HStack(spacing: 16) {
                                            Image(systemName: item.systemImage)
                                                .font(.callout.weight(.semibold))
                                                .foregroundStyle(item.tintColor)
                                                .frame(width: 38, height: 38)
                                                .background(
                                                    item.tintColor.opacity(0.18),
                                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                )

                                            Text(item.title)
                                                .font(.callout.weight(item == controller.selectedRoute ? .semibold : .regular))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.88)

                                            Spacer(minLength: 10)

                                            if item == controller.selectedRoute {
                                                Circle()
                                                    .fill(item.tintColor)
                                                    .frame(width: 10, height: 10)
                                            }
                                        }
                                        .padding(.vertical, 6)
                                    }
                                    .id(item)
                                    .focused($focusedTVRoute, equals: item)
                                }
                            }
                        }

                        Section("Tools") {
                            Button {
                                controller.reloadActiveRoute()
                            } label: {
                                Label("Reload Demo", systemImage: "arrow.clockwise")
                                    .padding(.vertical, 4)
                            }
                            .disabled(session == nil)

                            Button {
                                showVMLInspector = true
                            } label: {
                                Label("Inspect VML Source", systemImage: "chevron.left.forwardslash.chevron.right")
                                    .padding(.vertical, 4)
                            }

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
                                    Label("Run 200-Op Burst", systemImage: "bolt.fill")
                                        .padding(.vertical, 4)
                                }
                                .disabled(controller.isRunningBenchmark)
                            }
                        }
                    }
                    .task {
                        let target = controller.selectedRoute
                        proxy.scrollTo(target, anchor: .center)
                        await Task.yield()
                        proxy.scrollTo(target, anchor: .center)
                        focusedTVRoute = target
                    }
                    .onChange(of: controller.selectedRoute) { _, newRoute in
                        withAnimation {
                            proxy.scrollTo(newRoute, anchor: .center)
                        }
                    }
                }
            }
            .frame(width: 480)
            .background(.ultraThinMaterial)
            .focusSection()

            Divider()

            ZStack(alignment: .topTrailing) {
                if let session {
                    FyreView(session: session)
                        .id(session.id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = controller.startupError {
                    ContentUnavailableView(
                        "Showcase Engine Error",
                        systemImage: "exclamationmark.triangle",
                        description: Text(error)
                    )
                } else {
                    VStack(spacing: 18) {
                        ProgressView()
                        Text("Loading \(route.title)…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let session {
                    TVTelemetryPill(route: route, session: session, controller: controller)
                        .padding(.top, 34)
                        .padding(.trailing, 56)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusSection()
        }
        .ignoresSafeArea()
        .sheet(isPresented: $showVMLInspector) {
            VMLSourceInspectorView(
                route: controller.selectedRoute,
                controller: controller,
                onDismiss: { showVMLInspector = false }
            )
        }
    }
    #endif

    // MARK: - Apple Watch Shell (watchOS OLED List-to-Detail UI)

    #if os(watchOS)
    private var watchShell: some View {
        NavigationStack(path: $watchPath) {
            List {
                ForEach(ShowcaseSection.allCases) { section in
                    Section(section.rawValue) {
                        ForEach(section.routes) { item in
                            if item == .navigation {
                                Button {
                                    controller.selectedRoute = .navigation
                                    showWatchNavigationDemo = true
                                } label: {
                                    watchCatalogRow(for: item)
                                }
                            } else {
                                NavigationLink(value: item) {
                                    watchCatalogRow(for: item)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Fyre")
            .navigationDestination(for: ShowcaseRoute.self) { route in
                WatchDemoDetailView(route: route, controller: controller)
            }
        }
        .fullScreenCover(isPresented: $showWatchNavigationDemo) {
            WatchNavigationModalDemoView(
                controller: controller,
                onDismiss: { showWatchNavigationDemo = false }
            )
        }
    }

    @ViewBuilder
    private func watchCatalogRow(for item: ShowcaseRoute) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(item.tintColor)
                .frame(width: 28, height: 28)
                .background(item.tintColor.opacity(0.22), in: Circle())

            Text(item.watchTitle)
                .font(.body.weight(.medium))
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
    #endif
}

#if os(tvOS)
@MainActor
private struct TVTelemetryPill: View {
    let route: ShowcaseRoute
    let session: FyreTabSession
    let controller: ShowcaseController

    var body: some View {
        // Read lastSequence so @Observable invalidates whenever the node store mutates.
        let _ = session.store.lastSequence
        let path = session.navigation.path.last?.url.path ?? route.rawValue
        let nodes = session.store.nodeCount
        let latency = controller.latestCommitLatencyMs.map { String(format: "%.1f ms", $0) } ?? "--"

        HStack(spacing: 14) {
            Circle()
                .fill(Color.green)
                .frame(width: 9, height: 9)
            Text(path)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            Text("·")
                .foregroundStyle(.tertiary)
            Text("\(nodes) nodes")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("·")
                .foregroundStyle(.tertiary)
            Text(latency)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
    }
}
#endif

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

#if os(macOS) || os(iOS) || os(visionOS)
@MainActor
private struct CopySourceButton: View {
    let sourceProvider: @MainActor () -> String

    @State private var copied: Bool = false
    @State private var copiedResetTask: Task<Void, Never>?

    var body: some View {
        Button {
            copySource(sourceProvider())
            copied = true
            copiedResetTask?.cancel()
            copiedResetTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }
                copied = false
            }
        } label: {
            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .onDisappear {
            copiedResetTask?.cancel()
            copiedResetTask = nil
        }
    }

    private func copySource(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS) || os(visionOS)
        UIPasteboard.general.string = text
        #endif
    }
}
#endif

private struct VMLSourceInspectorView: View {
    private static let linesPerChunk = 20

    private struct SourceChunk: Identifiable {
        let id: Int
        let text: String
    }

    let route: ShowcaseRoute
    let controller: ShowcaseController
    let onDismiss: (() -> Void)?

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

    private static func chunkSource(_ text: String) -> [SourceChunk] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard !lines.isEmpty else { return [] }
        var chunks: [SourceChunk] = []
        chunks.reserveCapacity((lines.count + linesPerChunk - 1) / linesPerChunk)
        var index = 0
        while index < lines.count {
            let end = min(index + linesPerChunk, lines.count)
            chunks.append(SourceChunk(id: index, text: lines[index..<end].joined(separator: "\n")))
            index = end
        }
        return chunks
    }

    var body: some View {
        let currentSource = sourceText
        let chunks = Self.chunkSource(currentSource)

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
                CopySourceButton(sourceProvider: { controller.vmlSource(for: route) })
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
            .padding(.horizontal, tvHorizontalPadding)
            .padding(.vertical, tvVerticalPadding)

            Divider()

            #if os(tvOS)
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(chunks) { chunk in
                        Text(chunk.text)
                            .font(.system(size: sourceFontSize, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .focusable(true)
                    }
                }
                .padding(tvHorizontalPadding)
            }
            #else
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(chunks) { chunk in
                        Text(chunk.text)
                            .font(.system(size: sourceFontSize, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(tvHorizontalPadding)
            }
            #endif
        }
    }

    private var tvHorizontalPadding: CGFloat {
        #if os(tvOS)
        return 48
        #else
        return 14
        #endif
    }

    private var tvVerticalPadding: CGFloat {
        #if os(tvOS)
        return 24
        #else
        return 10
        #endif
    }

    private var sourceFontSize: CGFloat {
        #if os(tvOS)
        return 22
        #else
        return 11.5
        #endif
    }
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
        .task(id: "\(session?.id ?? 0)-\(lastSequence)-\(navPathCount)") {
            refreshGeometryCount()
            try? await Task.sleep(for: .milliseconds(50))
            guard !Task.isCancelled else { return }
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

// MARK: - Apple Watch Demo Detail & Modal Navigation Container

#if os(watchOS)
@MainActor
private struct WatchDemoDetailView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController

    var body: some View {
        let session = controller.sessionsByRoute[route]

        Group {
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
        .navigationTitle(route.watchTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    controller.selectedRoute = route
                    controller.reloadActiveRoute()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(session == nil)
            }
        }
        .onAppear {
            controller.selectedRoute = route
            if controller.sessionsByRoute[route] == nil {
                Task {
                    await controller.ensureStartedAndOpen(route)
                }
            }
        }
    }
}

/// Hosts `/navigation` (which owns its own VML `<NavigationStack>`) inside a
/// full-screen cover so watchOS never nests a `NavigationStack` inside another.
@MainActor
private struct WatchNavigationModalDemoView: View {
    let controller: ShowcaseController
    let onDismiss: () -> Void

    var body: some View {
        let session = controller.sessionsByRoute[.navigation]

        Group {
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
        .overlay(alignment: .bottomTrailing) {
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .tint(.secondary)
            .padding(6)
            .accessibilityLabel("Close Navigation Demo")
        }
        .onAppear {
            controller.selectedRoute = .navigation
            if controller.sessionsByRoute[.navigation] == nil {
                Task {
                    await controller.ensureStartedAndOpen(.navigation)
                }
            }
        }
    }
}
#endif

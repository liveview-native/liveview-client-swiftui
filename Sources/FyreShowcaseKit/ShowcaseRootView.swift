import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS) || os(visionOS)
import UIKit
#endif
import FyreBridge
import FyreSwiftUI

/// Fires its cleanup closure strictly when SwiftUI permanently destroys `ShowcaseRootView`'s
/// `@State` storage (window/scene teardown), rather than on transient `.onDisappear` events.
private final class ShowcaseTeardownToken: Sendable {
    private let onDeinit: @Sendable () -> Void

    init(onDeinit: @escaping @Sendable () -> Void) {
        self.onDeinit = onDeinit
    }

    deinit {
        onDeinit()
    }
}

/// Adaptive multiplatform root view for the Fyre SwiftUI Showcase across
/// **iPhone, iPad, Mac, Apple Vision Pro, Apple TV, and Apple Watch**.
///
/// - **macOS:** Categorized `NavigationSplitView` sidebar, toolbar controls, live status bar,
///   and an `.inspector` attached *outside* the split view (preserving `NavigationStack`
///   pop-to-root behavior on macOS).
/// - **iOS / iPadOS:** Unified adaptive container keeping `FyreView` in a stable structural slot
///   across `.compact` ↔ `.regular` size-class transitions (preventing `FyreView` teardown on
///   iPad Split View/rotation) with a single synchronized `.inspector` presentation.
/// - **visionOS:** Categorized `NavigationSplitView` paired with a non-conflicting trailing
///   VML inspector side panel (never colliding with VML `.sheet` presentations).
/// - **tvOS (Apple TV):** Overscan-safe focus-friendly sidebar rail, stage, and trailing
///   focusable VML inspector side panel (zero `.sheet` collision).
/// - **watchOS (Apple Watch):** Wrist-first list-to-detail catalog with lazy tab opening,
///   synchronized route navigation, and non-overlapping navigation modal controls.
@MainActor
public struct ShowcaseRootView: View {
    @State private var controller: ShowcaseController
    @State private var teardownToken: ShowcaseTeardownToken?
    #if os(macOS) || os(iOS) || os(visionOS)
    @State private var searchText: String = ""
    #endif
    #if os(iOS)
    @State private var showIPadSidebar: Bool = true
    @State private var showCompactCatalog: Bool = false
    #endif
    #if os(tvOS)
    @FocusState private var focusedTVRoute: ShowcaseRoute?
    #endif
    #if os(watchOS)
    @State private var watchPath: [ShowcaseRoute]
    @State private var watchModalRoute: ShowcaseRoute?
    #endif

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    #if os(visionOS)
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var isImmersiveSpaceOpen: Bool = false
    #endif

    public init() {
        self.init(controller: ShowcaseController())
    }

    public init(controller: ShowcaseController) {
        _controller = State(initialValue: controller)
        #if os(watchOS)
        let presentation = Self.initialWatchPresentation(for: controller)
        _watchPath = State(initialValue: presentation.path)
        _watchModalRoute = State(initialValue: presentation.modalRoute)
        #endif
    }

    #if os(watchOS)
    private static func usesWatchFullScreenModal(_ route: ShowcaseRoute) -> Bool {
        route == .navigation || route == .lifecycleAndPWA
    }

    private static func initialWatchPresentation(
        for controller: ShowcaseController
    ) -> (path: [ShowcaseRoute], modalRoute: ShowcaseRoute?) {
        let initialRoute: ShowcaseRoute?
        if controller.selectedRoute != .counter {
            initialRoute = controller.selectedRoute
        } else if let launchRoute = ShowcaseController.routeFromLaunchArguments() {
            initialRoute = launchRoute
        } else {
            initialRoute = nil
        }

        switch initialRoute {
        case let route? where usesWatchFullScreenModal(route):
            return ([], route)
        case let route?:
            return ([route], nil)
        case nil:
            return ([], nil)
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
            iosShell
            #else
            regularSplitShell
            #endif
        }
        .environment(controller.engine)
        .environment(controller.engine.modifierParser)
        .environment(\.fyreContext, FyreRenderContext(session: nil, engine: controller.engine))
        .task {
            if teardownToken == nil {
                let activeController = controller
                teardownToken = ShowcaseTeardownToken {
                    Task { @MainActor in
                        await activeController.shutdown()
                    }
                }
            }
            #if os(visionOS)
            controller.onOpenVisionVolume = {
                openWindow(id: "fyre-volume")
            }
            controller.onToggleVisionImmersive = {
                Task { @MainActor in
                    if isImmersiveSpaceOpen {
                        await dismissImmersiveSpace()
                        isImmersiveSpaceOpen = false
                        await controller.setVisionImmersiveOpen(false)
                    } else {
                        let result = await openImmersiveSpace(id: "fyre-immersive")
                        if case .opened = result {
                            isImmersiveSpaceOpen = true
                            await controller.setVisionImmersiveOpen(true)
                        }
                    }
                }
            }
            #endif
            #if os(watchOS)
            if !watchPath.isEmpty || watchModalRoute != nil {
                await controller.ensureStartedAndOpenActive()
            } else {
                await controller.ensureStarted()
            }
            #else
            await controller.ensureStartedAndOpenActive()
            #endif
        }
        .onChange(of: controller.selectedRoute) { _, newRoute in
            if controller.sessionsByRoute[newRoute] != nil {
                controller.syncDisplayedRouteIfReady(for: newRoute)
            } else {
                Task {
                    await controller.ensureStartedAndOpen(newRoute)
                }
            }
        }
    }

    // MARK: - Shared Sidebar Filtering

    #if os(macOS) || os(iOS) || os(visionOS)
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
    #endif

    // MARK: - macOS & visionOS Split Shell

    #if os(macOS) || os(visionOS)
    private var regularSplitShell: some View {
        let splitView = NavigationSplitView {
            sidebarContent
        } detail: {
            ShowcaseRouteDetailView(
                route: controller.selectedRoute,
                controller: controller,
                showVMLInspector: $controller.showVMLInspector,
                includeNavigationToolbar: true
            )
        }

        // macOS & visionOS: Use a trailing side panel instead of AppKit .inspector
        // so macOS NavigationSplitView + nested HSplitView/VSplitView/Table never
        // triggers AppKit's SplitViewChildController infinite constraint-update loop
        // (NSGenericException in -[NSWindow _postWindowNeedsUpdateConstraints]),
        // and visionOS VML .sheet presentations never collide with the inspector.
        return HStack(spacing: 0) {
            splitView
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if controller.showVMLInspector {
                Divider()
                VMLSourceInspectorView(
                    route: controller.selectedRoute,
                    controller: controller,
                    onDismiss: { controller.showVMLInspector = false }
                )
                #if os(macOS)
                .frame(width: 380)
                .background(Color(nsColor: .windowBackgroundColor))
                #else
                .frame(width: 420)
                .background(.regularMaterial)
                #endif
            }
        }
    }

    private var sidebarSelection: Binding<ShowcaseRoute?> {
        Binding(
            get: { controller.selectedRoute },
            set: { newRoute in
                if let newRoute {
                    controller.selectRoute(newRoute)
                }
            }
        )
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

            runtimeMetadataSection
        }
        .listStyle(.sidebar)
        .searchable(text: $searchText, placement: .sidebar, prompt: "Filter demos")
        .navigationTitle("Fyre Showcase")
        .navigationSplitViewColumnWidth(min: 225, ideal: 250, max: 310)
    }
    #endif

    #if os(macOS) || os(iOS) || os(visionOS)
    private var runtimeMetadataSection: some View {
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
    #endif

    // MARK: - Unified iOS & iPadOS Adaptive Shell

    #if os(iOS)
    /// Keeps `ShowcaseRouteDetailView` (and its inner `FyreView`) in a single permanent
    /// structural slot across `.compact` ↔ `.regular` transitions while syncing a single
    /// adaptive `.inspector(isPresented: $showVMLInspector)` across both size classes.
    private var iosShell: some View {
        let route = controller.selectedRoute
        let session = controller.sessionsByRoute[route]
        let isCompact = horizontalSizeClass == .compact

        return HStack(spacing: 0) {
            if !isCompact && showIPadSidebar {
                NavigationStack {
                    iosSidebarContent
                }
                .frame(width: 270)

                Divider()
            }

            VStack(spacing: 0) {
                if isCompact {
                    compactHeaderBar(route: route, session: session)
                } else {
                    regularIPadHeaderBar(route: route, session: session)
                }
                Divider()

                ShowcaseRouteDetailView(
                    route: route,
                    controller: controller,
                    showVMLInspector: $controller.showVMLInspector,
                    includeNavigationToolbar: false
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .inspector(isPresented: $controller.showVMLInspector) {
            VMLSourceInspectorView(
                route: controller.selectedRoute,
                controller: controller,
                onDismiss: isCompact ? { controller.showVMLInspector = false } : nil
            )
            .inspectorColumnWidth(min: 320, ideal: 420, max: 600)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCompactCatalog) {
            ShowcaseCatalogSheet(
                selectedRoute: $controller.selectedRoute,
                engine: controller.engine,
                onDismiss: { showCompactCatalog = false }
            )
        }
        .onChange(of: horizontalSizeClass) { _, newSizeClass in
            if newSizeClass != .compact {
                showCompactCatalog = false
            }
        }
    }

    private var iosSidebarContent: some View {
        List {
            ForEach(filteredSections, id: \.section) { group in
                Section(group.section.rawValue) {
                    ForEach(group.routes) { route in
                        let isSelected = route == controller.selectedRoute
                        Button {
                            controller.selectRoute(route)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: route.systemImage)
                                    .foregroundStyle(route.tintColor)
                                    .frame(width: 22)
                                Text(route.title)
                                    .foregroundStyle(.primary)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            isSelected ? Color.accentColor.opacity(0.14) : Color.clear
                        )
                    }
                }
            }

            runtimeMetadataSection
        }
        .listStyle(.sidebar)
        .searchable(text: $searchText, prompt: "Filter demos")
        .navigationTitle("Fyre Showcase")
    }

    @ViewBuilder
    private func regularIPadHeaderBar(route: ShowcaseRoute, session: FyreTabSession?) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    showIPadSidebar.toggle()
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 32, height: 32)
                    .background(.quinary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showIPadSidebar ? "Hide Sidebar" : "Show Sidebar")

            if let session, session.navigation.path.count > 0 {
                Button {
                    session.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .background(.quinary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Go Back")
            }

            Image(systemName: route.systemImage)
                .foregroundStyle(route.tintColor)
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 1) {
                Text(route.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(session?.navigation.path.last?.url.path ?? route.rawValue)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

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
                    Label("Run Burst", systemImage: "bolt.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(controller.isRunningBenchmark)
            }

            Button {
                controller.reloadActiveRoute()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
                    .frame(width: 32, height: 32)
                    .background(.quinary, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(session == nil)
            .accessibilityLabel("Reload Demo")

            Button {
                controller.showVMLInspector.toggle()
            } label: {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(controller.showVMLInspector ? Color.accentColor : Color.primary)
                    .frame(width: 32, height: 32)
                    .background(
                        controller.showVMLInspector ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Toggle VML Source Inspector")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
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
                controller.showVMLInspector = false
                showCompactCatalog = true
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
                showCompactCatalog = false
                controller.showVMLInspector.toggle()
            } label: {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(controller.showVMLInspector ? Color.accentColor : Color.primary)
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
        let session = controller.displayedSession
        let statusRoute = controller.sessionsByRoute[route] != nil
            ? route
            : (controller.displayedRoute ?? route)

        return HStack(spacing: 0) {
            // Persistent frosted-glass sidebar rail kept inside tvOS overscan safe areas
            // so Siri Remote Left/Right moves cleanly between sidebar, stage, and inspector.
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
                        Text("\(ShowcaseRoute.allCases.count) SwiftUI VML Demos")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 16)

                ScrollViewReader { proxy in
                    List {
                        ForEach(ShowcaseSection.allCases) { section in
                            Section(section.rawValue) {
                                ForEach(section.routes) { item in
                                    Button {
                                        controller.selectRoute(item)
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
                                controller.showVMLInspector.toggle()
                            } label: {
                                Label(
                                    controller.showVMLInspector ? "Hide VML Source" : "Inspect VML Source",
                                    systemImage: "chevron.left.forwardslash.chevron.right"
                                )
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
            .frame(width: 440)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .focusSection()

            Divider()

            VStack(spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    if let session {
                        FyreView(session: session, reachability: controller.reachability)
                            .id(session.id)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = controller.startupError {
                        ContentUnavailableView(
                            "Showcase Engine Error",
                            systemImage: "exclamationmark.triangle",
                            description: Text(error)
                        )
                    } else {
                        DelayedLoadingPlaceholder(label: "Loading \(route.title)…", isTV: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if let session {
                        TVTelemetryPill(route: statusRoute, session: session, controller: controller)
                            .padding(.top, 16)
                            .padding(.trailing, 24)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focusSection()

                if route == .lifecycleAndPWA {
                    Divider()

                    ShowcaseLifecycleSimulatorBar(controller: controller)
                        .focusSection()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Side-panel VML inspector avoids outer .sheet collisions with VML .sheet presentations.
            if controller.showVMLInspector {
                Divider()
                VMLSourceInspectorView(
                    route: controller.selectedRoute,
                    controller: controller,
                    onDismiss: { controller.showVMLInspector = false }
                )
                .frame(width: 560)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .focusSection()
                .onExitCommand {
                    controller.showVMLInspector = false
                }
            }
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
                            if Self.usesWatchFullScreenModal(item) {
                                Button {
                                    controller.selectedRoute = item
                                    watchModalRoute = item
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
        .onChange(of: watchPath) { _, newPath in
            if let topRoute = newPath.last, controller.selectedRoute != topRoute {
                controller.selectedRoute = topRoute
            } else if newPath.isEmpty && controller.isLifecycleOfflineSimulated {
                controller.setLifecycleOffline(false)
            }
        }
        .onChange(of: controller.selectedRoute) { _, newRoute in
            if Self.usesWatchFullScreenModal(newRoute) {
                if !watchPath.isEmpty {
                    watchPath.removeAll()
                }
                if watchModalRoute != newRoute {
                    watchModalRoute = newRoute
                }
            } else {
                if watchModalRoute != nil {
                    watchModalRoute = nil
                }
                if watchPath.last != newRoute {
                    watchPath = [newRoute]
                }
            }
        }
        .onChange(of: watchModalRoute) { _, newModalRoute in
            if newModalRoute != .lifecycleAndPWA && controller.isLifecycleOfflineSimulated {
                controller.setLifecycleOffline(false)
            }
        }
        .fullScreenCover(item: $watchModalRoute) { modalRoute in
            WatchNavigationModalDemoView(
                route: modalRoute,
                controller: controller,
                onDismiss: { watchModalRoute = nil }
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
            .searchable(text: $searchText, prompt: "Search \(ShowcaseRoute.allCases.count) SwiftUI demos")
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

// MARK: - Detail Container & Live Status Bar

#if os(macOS) || os(iOS) || os(visionOS)
private struct ShowcaseRouteDetailView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController
    @Binding var showVMLInspector: Bool
    let includeNavigationToolbar: Bool

    var body: some View {
        let routeSession = controller.sessionsByRoute[route]
        let session = routeSession ?? controller.displayedSession
        let statusRoute = routeSession != nil
            ? route
            : (controller.displayedRoute ?? route)

        let base = VStack(spacing: 0) {
            contentArea(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                #if os(macOS)
                .background(Color(nsColor: .windowBackgroundColor))
                #endif

            if route == .lifecycleAndPWA {
                Divider()

                ShowcaseLifecycleSimulatorBar(controller: controller)
            }

            Divider()

            LiveStatusBar(
                route: statusRoute,
                session: session,
                controller: controller
            )
        }

        if includeNavigationToolbar {
            base
                .navigationTitle(route.title)
                #if os(macOS)
                .navigationSubtitle(routeSession?.navigation.path.last?.url.path ?? route.rawValue)
                #endif
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        if let routeSession, routeSession.navigation.path.count > 0 {
                            Button {
                                routeSession.goBack()
                            } label: {
                                Label("Back", systemImage: "chevron.backward")
                            }
                        }
                    }

                    if route == .benchmark, let routeSession {
                        ToolbarItem(placement: .automatic) {
                            Button {
                                Task {
                                    await controller.runBenchmarkBursts(
                                        count: 1,
                                        tabID: routeSession.id,
                                        session: routeSession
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
                        .disabled(routeSession == nil)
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
            FyreView(session: session, reachability: controller.reachability)
                .id(session.id)
        } else if let error = controller.startupError {
            ContentUnavailableView(
                "Showcase Engine Error",
                systemImage: "exclamationmark.triangle",
                description: Text(error)
            )
        } else {
            DelayedLoadingPlaceholder(label: "Loading \(route.rawValue)…", isTV: false)
        }
    }
}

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

private struct LiveStatusBar: View {
    let route: ShowcaseRoute
    let session: FyreTabSession?
    let controller: ShowcaseController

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
        let nodeCount = session?.store.nodeCount ?? 0
        let trackedGeometryCount = session?.trackedGeometryCount ?? 0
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
        .background(.bar)
    }

    private var statusDivider: some View {
        Divider()
            .frame(height: 11)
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

// MARK: - Delayed Loading Placeholder

/// Suppresses transient spinner flashes for sub-180ms local tab opens while still surfacing
/// a loading indicator if an asynchronous route genuinely takes noticeable time.
private struct DelayedLoadingPlaceholder: View {
    let label: String
    let isTV: Bool

    @State private var showSpinner: Bool = false

    var body: some View {
        Group {
            if showSpinner {
                VStack(spacing: isTV ? 18 : 10) {
                    ProgressView()
                    if !label.isEmpty {
                        Text(label)
                            .font(isTV ? .callout : .caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Color.clear
            }
        }
        .task(id: label) {
            showSpinner = false
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            showSpinner = true
        }
    }
}

// MARK: - VML Source Inspector

#if !os(watchOS)
private struct VMLSourceInspectorView: View {
    private static let linesPerChunk = 20

    private struct SourceChunk: Identifiable, Equatable {
        let id: Int
        let lineNumbers: String
        let attributedText: AttributedString
    }

    private struct HighlightCacheKey: Equatable {
        let source: String
        let colorScheme: ColorScheme
    }

    let route: ShowcaseRoute
    let controller: ShowcaseController
    let onDismiss: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var cachedKey: HighlightCacheKey?
    @State private var cachedChunks: [SourceChunk] = []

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

    private static func chunkAndHighlight(_ text: String, colorScheme: ColorScheme) -> [SourceChunk] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard !lines.isEmpty else { return [] }
        let lineWidth = max(2, String(lines.count).count)
        var chunks: [SourceChunk] = []
        chunks.reserveCapacity((lines.count + linesPerChunk - 1) / linesPerChunk)
        var index = 0
        while index < lines.count {
            let end = min(index + linesPerChunk, lines.count)
            let sliceText = lines[index..<end].joined(separator: "\n")
            let numbers = ((index + 1)...end)
                .map { num in
                    let raw = String(num)
                    let pad = max(0, lineWidth - raw.count)
                    return String(repeating: " ", count: pad) + raw
                }
                .joined(separator: "\n")
            chunks.append(
                SourceChunk(
                    id: index,
                    lineNumbers: numbers,
                    attributedText: VMLSyntaxHighlighter.highlight(sliceText, colorScheme: colorScheme)
                )
            )
            index = end
        }
        return chunks
    }

    var body: some View {
        let currentKey = HighlightCacheKey(source: sourceText, colorScheme: colorScheme)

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
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(cachedChunks) { chunk in
                        HStack(alignment: .top, spacing: 14) {
                            Text(chunk.lineNumbers)
                                .font(.system(size: sourceFontSize, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.trailing)
                            Text(chunk.attributedText)
                                .font(.system(size: sourceFontSize, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 2)
                        .focusable(true)
                    }
                }
                .padding(tvHorizontalPadding)
            }
            #else
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(cachedChunks) { chunk in
                        HStack(alignment: .top, spacing: 12) {
                            Text(chunk.lineNumbers)
                                .font(.system(size: sourceFontSize, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.trailing)
                                .accessibilityHidden(true)
                            Text(chunk.attributedText)
                                .font(.system(size: sourceFontSize, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(tvHorizontalPadding)
            }
            #endif
        }
        .onChange(of: currentKey, initial: true) { _, newKey in
            guard newKey != cachedKey else { return }
            cachedKey = newKey
            cachedChunks = Self.chunkAndHighlight(newKey.source, colorScheme: newKey.colorScheme)
        }
    }

    private var tvHorizontalPadding: CGFloat {
        #if os(tvOS)
        return 32
        #else
        return 14
        #endif
    }

    private var tvVerticalPadding: CGFloat {
        #if os(tvOS)
        return 20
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
#endif

// MARK: - Apple Watch Demo Detail & Modal Navigation Container

#if os(watchOS)
@MainActor
private struct WatchDemoDetailView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController

    var body: some View {
        let session = controller.sessionsByRoute[route]

        VStack(spacing: 0) {
            Group {
                if let session {
                    FyreView(session: session, reachability: controller.reachability)
                        .id(session.id)
                } else if let error = controller.startupError {
                    ContentUnavailableView(
                        "Error",
                        systemImage: "exclamationmark.triangle",
                        description: Text(error)
                    )
                } else {
                    DelayedLoadingPlaceholder(label: "", isTV: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if route == .lifecycleAndPWA {
                ShowcaseLifecycleSimulatorBar(controller: controller)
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
        .task(id: route) {
            if controller.selectedRoute != route {
                controller.selectedRoute = route
            }
            if controller.sessionsByRoute[route] == nil {
                await controller.ensureStartedAndOpen(route)
            }
        }
    }
}

/// Hosts VML routes that own their own `<NavigationStack>` (`/navigation`, `/lifecycle`) inside a
/// full-screen cover so watchOS never nests a `NavigationStack` inside another,
/// with a dedicated top bar so the close button never overlaps bottom VML controls.
@MainActor
private struct WatchNavigationModalDemoView: View {
    let route: ShowcaseRoute
    let controller: ShowcaseController
    let onDismiss: () -> Void

    var body: some View {
        let session = controller.sessionsByRoute[route]

        VStack(spacing: 0) {
            HStack {
                Button {
                    onDismiss()
                } label: {
                    Label("Close", systemImage: "xmark.circle.fill")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Close \(route.watchTitle) Demo")

                Spacer()

                Button {
                    controller.selectedRoute = route
                    controller.reloadActiveRoute()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(session == nil)
                .accessibilityLabel("Reload \(route.watchTitle) Demo")
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)
            .padding(.bottom, 4)

            Group {
                if let session {
                    FyreView(session: session, reachability: controller.reachability)
                        .id(session.id)
                } else if let error = controller.startupError {
                    ContentUnavailableView(
                        "Error",
                        systemImage: "exclamationmark.triangle",
                        description: Text(error)
                    )
                } else {
                    DelayedLoadingPlaceholder(label: "", isTV: false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if route == .lifecycleAndPWA {
                ShowcaseLifecycleSimulatorBar(controller: controller)
            }
        }
        .task(id: route) {
            if controller.selectedRoute != route {
                controller.selectedRoute = route
            }
            if controller.sessionsByRoute[route] == nil {
                await controller.ensureStartedAndOpen(route)
            }
        }
    }
}
#endif

// MARK: - Lifecycle & PWA Simulator Bar (All 5 Apple Platforms)

/// Platform-adapted control bar mounted outside `FyreView` for `/lifecycle` so users can
/// simulate offline mode, cold installs, connection states, HTTP 503 errors, and `<head>`
/// cache invalidation even while full-screen `replace` lifecycle templates are active.
@MainActor
private struct ShowcaseLifecycleSimulatorBar: View {
    let controller: ShowcaseController

    #if os(watchOS)
    @State private var showSimulatorSheet: Bool = false
    #endif

    private var hasLifecycleSession: Bool {
        controller.sessionsByRoute[.lifecycleAndPWA] != nil
    }

    var body: some View {
        #if os(watchOS)
        watchBar
        #elseif os(tvOS)
        tvBar
        #else
        desktopAndTouchBar
        #endif
    }

    #if os(macOS) || os(iOS) || os(visionOS)
    private var desktopAndTouchBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(controller.isLifecycleOfflineSimulated ? Color.orange : Color.green)
                                .frame(width: 7, height: 7)
                            Text(controller.isLifecycleOfflineSimulated ? "Offline" : "Online")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(controller.isLifecycleOfflineSimulated ? .orange : .green)
                        }

                        Text("•")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text(controller.activeLifecycleConnectionStateLabel)
                            .font(.caption.weight(.medium).monospaced())
                            .foregroundStyle(.primary)

                        Text("•")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text(controller.activeLifecycleTemplateTierLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.quinary, in: Capsule())
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Text("Offline")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Toggle(
                        "Simulate Offline",
                        isOn: Binding(
                            get: { controller.isLifecycleOfflineSimulated },
                            set: { controller.setLifecycleOffline($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    #if os(macOS)
                    .controlSize(.mini)
                    #else
                    .controlSize(.small)
                    #endif
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        Task {
                            await controller.simulateLifecycleFreshOfflineInstall()
                        }
                    } label: {
                        Label("Cold Offline", systemImage: "icloud.slash")
                    }
                    .tint(.orange)

                    Button {
                        controller.simulateLifecycleConnectionState(.launch)
                    } label: {
                        Label("Launch", systemImage: "sparkles")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(.connecting)
                    } label: {
                        Label("Connecting", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(
                            .disconnected(reason: "Simulated disconnect from Lifecycle Simulator")
                        )
                    } label: {
                        Label("Disconnected", systemImage: "wifi.slash")
                    }
                    .tint(.orange)
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.triggerLifecycleHTTPError()
                    } label: {
                        Label("HTTP 503", systemImage: "exclamationmark.triangle")
                    }
                    .tint(.red)
                    .disabled(!hasLifecycleSession)

                    Button {
                        Task {
                            await controller.restoreLifecycleConnected()
                        }
                    } label: {
                        Label("Connected", systemImage: "checkmark.circle")
                    }
                    .tint(.green)

                    Button {
                        controller.clearLifecycleHeadCache()
                    } label: {
                        Label("Clear Cache", systemImage: "trash")
                    }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
    }
    #endif

    #if os(tvOS)
    private var tvBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isLifecycleOfflineSimulated ? Color.orange : Color.green)
                        .frame(width: 11, height: 11)
                    Text(controller.isLifecycleOfflineSimulated ? "Offline" : "Online")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(controller.isLifecycleOfflineSimulated ? .orange : .green)
                }

                Text("•")
                    .foregroundStyle(.tertiary)

                Text(controller.activeLifecycleConnectionStateLabel)
                    .font(.callout.weight(.medium).monospaced())

                Text("•")
                    .foregroundStyle(.tertiary)

                Text(controller.activeLifecycleTemplateTierLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(.quinary, in: Capsule())

                Spacer(minLength: 12)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    Button {
                        Task {
                            await controller.simulateLifecycleFreshOfflineInstall()
                        }
                    } label: {
                        Label("Cold Offline", systemImage: "icloud.slash")
                    }

                    Button {
                        controller.setLifecycleOffline(!controller.isLifecycleOfflineSimulated)
                    } label: {
                        Label(
                            controller.isLifecycleOfflineSimulated ? "Go Online" : "Go Offline",
                            systemImage: controller.isLifecycleOfflineSimulated ? "wifi" : "wifi.slash"
                        )
                    }

                    Button {
                        controller.simulateLifecycleConnectionState(.launch)
                    } label: {
                        Label("Launch", systemImage: "sparkles")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(.connecting)
                    } label: {
                        Label("Connecting", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(
                            .disconnected(reason: "Simulated disconnect from Apple TV")
                        )
                    } label: {
                        Label("Disconnected", systemImage: "wifi.exclamationmark")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.triggerLifecycleHTTPError()
                    } label: {
                        Label("503 Error", systemImage: "exclamationmark.triangle")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        Task {
                            await controller.restoreLifecycleConnected()
                        }
                    } label: {
                        Label("Connected", systemImage: "checkmark.circle")
                    }

                    Button {
                        controller.clearLifecycleHeadCache()
                    } label: {
                        Label("Clear Cache", systemImage: "trash")
                    }
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 6)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }
    #endif

    #if os(watchOS)
    private var watchBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(controller.isLifecycleOfflineSimulated ? Color.orange : Color.green)
                .frame(width: 6, height: 6)

            Text(controller.activeLifecycleConnectionStateLabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer(minLength: 4)

            Button("Simulate") {
                showSimulatorSheet = true
            }
            .font(.caption2.weight(.semibold))
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .sheet(isPresented: $showSimulatorSheet) {
            WatchLifecycleSimulatorSheet(controller: controller)
        }
    }
    #endif
}

#if os(watchOS)
@MainActor
private struct WatchLifecycleSimulatorSheet: View {
    let controller: ShowcaseController

    @Environment(\.dismiss) private var dismiss

    private var hasLifecycleSession: Bool {
        controller.sessionsByRoute[.lifecycleAndPWA] != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Status") {
                    LabeledContent("Network", value: controller.isLifecycleOfflineSimulated ? "Offline" : "Online")
                    LabeledContent("State", value: controller.activeLifecycleConnectionStateLabel)
                    LabeledContent("Tier", value: controller.activeLifecycleTemplateTierLabel)
                }

                Section("Simulate") {
                    Toggle(
                        "Offline",
                        isOn: Binding(
                            get: { controller.isLifecycleOfflineSimulated },
                            set: { controller.setLifecycleOffline($0) }
                        )
                    )

                    Button {
                        dismiss()
                        Task {
                            await controller.simulateLifecycleFreshOfflineInstall()
                        }
                    } label: {
                        Label("Cold Install (Offline)", systemImage: "icloud.slash")
                    }

                    Button {
                        controller.simulateLifecycleConnectionState(.launch)
                        dismiss()
                    } label: {
                        Label("Launch", systemImage: "sparkles")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(.connecting)
                        dismiss()
                    } label: {
                        Label("Connecting", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.simulateLifecycleConnectionState(
                            .disconnected(reason: "Simulated disconnect on Apple Watch")
                        )
                        dismiss()
                    } label: {
                        Label("Disconnected", systemImage: "wifi.slash")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        controller.triggerLifecycleHTTPError()
                        dismiss()
                    } label: {
                        Label("HTTP 503", systemImage: "exclamationmark.triangle")
                    }
                    .disabled(!hasLifecycleSession)

                    Button {
                        dismiss()
                        Task {
                            await controller.restoreLifecycleConnected()
                        }
                    } label: {
                        Label("Connected", systemImage: "checkmark.circle")
                    }

                    Button {
                        controller.clearLifecycleHeadCache()
                        dismiss()
                    } label: {
                        Label("Clear <head> Cache", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("Simulate")
        }
    }
}
#endif

//
//  NavigationStack.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

/// Engine-coordinated SwiftUI `NavigationStack` driven by `session.navigation` (`NavigationCoordinator`).
///
/// - Pushes and pops reflect `session.navigation.path`.
/// - User swipe-back / Back taps invoke `session.navigation.handleUserPop(newPathCount:)` -> `session.goBack()`.
/// - Frozen `FyreNodeSnapshot`s render outgoing pages smoothly during interactive swipe-back animations.
/// - Presents modal sheets and full-screen covers bound to `activeSheet` / `activeFullScreenCover`.
/// - Declarative `<NavigationLink>` children work seamlessly inside root and pushed views.
struct NavigationStack: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var stackID: String? {
        node.attributeValue(for: "id")
    }

    var body: some View {
        if let session {
            AttachedNavigationStackView(
                session: session,
                preferredStackID: stackID,
                fallbackNode: node,
                fyreNamespace: fyreNamespace
            )
        } else {
            // Resilient fallback if rendered outside a FyreTabSession environment.
            node.childrenViews()
        }
    }
}

/// Hosts `SwiftUI.NavigationStack` with genuine `@State`-backed `path`, `sheet`, and
/// `fullScreenCover` bindings synchronized bidirectionally with `session.navigation`.
///
/// Using `@State` bindings ensures macOS and iOS `SwiftUI.NavigationStack` reliably
/// execute programmatic pushes, single pops, and multi-level `popToRoot` (`removeAll`)
/// without dropping transitions on computed `Binding(get:set:)` closures.
private struct AttachedNavigationStackView: View {
    let session: FyreTabSession
    let preferredStackID: String?
    let fallbackNode: FyreNode
    let fyreNamespace: Namespace.ID?

    @State private var navPath: [NavigationCoordinator.StackEntry]
    @State private var presentedSheet: NavigationCoordinator.StackEntry?
    @State private var presentedCover: NavigationCoordinator.StackEntry?

    init(
        session: FyreTabSession,
        preferredStackID: String?,
        fallbackNode: FyreNode,
        fyreNamespace: Namespace.ID?
    ) {
        self.session = session
        self.preferredStackID = preferredStackID
        self.fallbackNode = fallbackNode
        self.fyreNamespace = fyreNamespace
        _navPath = State(initialValue: session.navigation.path)
        _presentedSheet = State(initialValue: session.navigation.activeSheet)
        _presentedCover = State(initialValue: session.navigation.activeFullScreenCover)
    }

    var body: some View {
        let coordinatorPath = session.navigation.path
        let coordinatorSheet = session.navigation.activeSheet
        let coordinatorCover = session.navigation.activeFullScreenCover

        #if os(macOS)
        SwiftUI.Group {
            stackView
                .sheet(item: $presentedSheet) { entry in
                    NavigationModalView(
                        entry: entry,
                        isTop: session.navigation.activeFullScreenCover == nil,
                        preferredStackID: preferredStackID,
                        fallbackNode: fallbackNode
                    )
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
        }
        .sheet(item: $presentedCover) { entry in
            NavigationModalView(
                entry: entry,
                isTop: true,
                preferredStackID: preferredStackID,
                fallbackNode: fallbackNode
            )
            .fyreSessionEnvironment(session, namespace: fyreNamespace)
        }
        .onAppear {
            if navPath != session.navigation.path {
                navPath = session.navigation.path
            }
            if presentedSheet != session.navigation.activeSheet {
                presentedSheet = session.navigation.activeSheet
            }
            if presentedCover != session.navigation.activeFullScreenCover {
                presentedCover = session.navigation.activeFullScreenCover
            }
        }
        .onChange(of: coordinatorPath) { _, newPath in
            if navPath != newPath {
                if newPath.isEmpty {
                    navPath.removeAll()
                } else {
                    navPath = newPath
                }
            }
        }
        .onChange(of: navPath) { _, newPath in
            syncPathToCoordinator(newPath)
        }
        .onChange(of: coordinatorSheet) { _, newSheet in
            if presentedSheet != newSheet {
                presentedSheet = newSheet
            }
        }
        .onChange(of: presentedSheet) { _, newSheet in
            syncSheetToCoordinator(newSheet)
        }
        .onChange(of: coordinatorCover) { _, newCover in
            if presentedCover != newCover {
                presentedCover = newCover
            }
        }
        .onChange(of: presentedCover) { _, newCover in
            syncCoverToCoordinator(newCover)
        }
        #else
        stackView
            .sheet(item: $presentedSheet) { entry in
                NavigationModalView(
                    entry: entry,
                    isTop: session.navigation.activeFullScreenCover == nil,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
            .fullScreenCover(item: $presentedCover) { entry in
                NavigationModalView(
                    entry: entry,
                    isTop: true,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
            .onAppear {
            if navPath != session.navigation.path {
                navPath = session.navigation.path
            }
            if presentedSheet != session.navigation.activeSheet {
                presentedSheet = session.navigation.activeSheet
            }
            if presentedCover != session.navigation.activeFullScreenCover {
                presentedCover = session.navigation.activeFullScreenCover
            }
        }
        .onChange(of: coordinatorPath) { _, newPath in
                if navPath != newPath {
                    if newPath.isEmpty {
                        navPath.removeAll()
                    } else {
                        navPath = newPath
                    }
                }
            }
            .onChange(of: navPath) { _, newPath in
                syncPathToCoordinator(newPath)
            }
            .onChange(of: coordinatorSheet) { _, newSheet in
                if presentedSheet != newSheet {
                    presentedSheet = newSheet
                }
            }
            .onChange(of: presentedSheet) { _, newSheet in
                syncSheetToCoordinator(newSheet)
            }
            .onChange(of: coordinatorCover) { _, newCover in
                if presentedCover != newCover {
                    presentedCover = newCover
                }
            }
            .onChange(of: presentedCover) { _, newCover in
                syncCoverToCoordinator(newCover)
            }
        #endif
    }

    private var stackView: some View {
        SwiftUI.NavigationStack(path: $navPath) {
            NavigationRootContentView(
                preferredStackID: preferredStackID,
                fallbackNode: fallbackNode
            )
            .fyreSessionEnvironment(session, namespace: fyreNamespace)
            .navigationDestination(for: NavigationCoordinator.StackEntry.self) { entry in
                NavigationDestinationContentView(
                    entry: entry,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
        }
    }

    private func syncPathToCoordinator(_ newPath: [NavigationCoordinator.StackEntry]) {
        guard newPath != session.navigation.path else { return }
        if newPath.count < session.navigation.path.count {
            session.navigation.handleUserPop(newPathCount: newPath.count) { popCount in
                for _ in 0..<popCount {
                    session.goBack()
                }
            }
        } else {
            session.navigation.path = newPath
        }
    }

    private func syncSheetToCoordinator(_ newSheet: NavigationCoordinator.StackEntry?) {
        guard newSheet != session.navigation.activeSheet else { return }
        if newSheet == nil {
            session.navigation.handleSheetDismissed {
                session.goBack()
            }
        } else {
            session.navigation.activeSheet = newSheet
        }
    }

    private func syncCoverToCoordinator(_ newCover: NavigationCoordinator.StackEntry?) {
        guard newCover != session.navigation.activeFullScreenCover else { return }
        if newCover == nil {
            session.navigation.handleFullScreenCoverDismissed {
                session.goBack()
            }
        } else {
            session.navigation.activeFullScreenCover = newCover
        }
    }
}

/// Resolves the live `<NavigationStack>` node from `session.store.root` so pushed
/// destinations and root views never read a stale value-captured `FyreNode`.
@MainActor
private func liveNavigationStackNode(
    in session: FyreTabSession,
    preferredID: String?,
    fallback: FyreNode
) -> FyreNode {
    if let root = session.store.root,
       let liveStack = NavigationStackLookup.find(in: root, preferredID: preferredID)
    {
        return liveStack
    }
    return fallback
}

private struct NavigationRootContentView: View {
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let session {
            let isRootActive = session.navigation.path.isEmpty
                && session.navigation.activeSheet == nil
                && session.navigation.activeFullScreenCover == nil
            if isRootActive {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            } else if let rootKey = session.navigation.rootEntry?.id,
                      let snapshot = session.navigation.snapshot(for: rootKey)
            {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: preferredStackID)
            } else {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            }
        } else {
            fallbackNode.childrenViews()
        }
    }
}

private struct NavigationDestinationContentView: View {
    let entry: NavigationCoordinator.StackEntry
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let session {
            let isEntryActive = session.navigation.path.last?.id == entry.id
                && session.navigation.activeSheet == nil
                && session.navigation.activeFullScreenCover == nil
            if isEntryActive {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            } else if let snapshot = session.navigation.snapshot(for: entry.id) {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: preferredStackID)
            } else {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            }
        } else {
            fallbackNode.childrenViews()
        }
    }
}

private struct NavigationModalView: View {
    let entry: NavigationCoordinator.StackEntry
    let isTop: Bool
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let session {
            if isTop {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            } else if let snapshot = session.navigation.snapshot(for: entry.id) {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: preferredStackID)
            } else {
                liveNavigationStackNode(
                    in: session,
                    preferredID: preferredStackID,
                    fallback: fallbackNode
                ).childrenViews()
            }
        } else {
            fallbackNode.childrenViews()
        }
    }
}

/// Renders a frozen `FyreNodeSnapshot` while avoiding nested `NavigationStack` duplication.
private struct FrozenNavigationSnapshotView: View {
    let snapshot: FyreNodeSnapshot
    let preferredStackID: String?

    var body: some View {
        let frozenRoot = snapshot.toFyreNode()
        SwiftUI.Group {
            if let stackNode = NavigationStackLookup.find(in: frozenRoot, preferredID: preferredStackID) {
                stackNode.childrenViews()
            } else {
                NodeView(node: frozenRoot)
            }
        }
        .allowsHitTesting(false)
    }
}

private enum NavigationStackLookup {
    @MainActor
    static func find(in node: FyreNode, preferredID: String?) -> FyreNode? {
        if let preferredID, let exactMatch = search(in: node, matchingID: preferredID) {
            return exactMatch
        }
        return search(in: node, matchingID: nil)
    }

    @MainActor
    private static func search(in node: FyreNode, matchingID: String?) -> FyreNode? {
        if node.tagName == "NavigationStack" {
            if matchingID == nil || node.attributeValue(for: "id") == matchingID {
                return node
            }
        }
        for child in node.children {
            if let match = search(in: child, matchingID: matchingID) {
                return match
            }
        }
        return nil
    }
}

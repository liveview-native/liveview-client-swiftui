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

    @Environment(FyreTabSession.self) private var session
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var stackID: String? {
        node.attributeValue(for: "id")
    }

    private var isRootActive: Bool {
        session.navigation.path.isEmpty
            && session.navigation.activeSheet == nil
            && session.navigation.activeFullScreenCover == nil
    }

    private func isEntryActive(_ entry: NavigationCoordinator.StackEntry) -> Bool {
        session.navigation.path.last?.id == entry.id
            && session.navigation.activeSheet == nil
            && session.navigation.activeFullScreenCover == nil
    }

    private var pathBinding: Binding<[NavigationCoordinator.StackEntry]> {
        Binding(
            get: { session.navigation.path },
            set: { newPath in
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
        )
    }

    private var sheetBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: { session.navigation.activeSheet },
            set: { newValue in
                if newValue == nil {
                    session.navigation.handleSheetDismissed {
                        session.goBack()
                    }
                } else {
                    session.navigation.activeSheet = newValue
                }
            }
        )
    }

    private var fullScreenCoverBinding: Binding<NavigationCoordinator.StackEntry?> {
        Binding(
            get: { session.navigation.activeFullScreenCover },
            set: { newValue in
                if newValue == nil {
                    session.navigation.handleFullScreenCoverDismissed {
                        session.goBack()
                    }
                } else {
                    session.navigation.activeFullScreenCover = newValue
                }
            }
        )
    }

    var body: some View {
        #if os(macOS)
        SwiftUI.Group {
            stackView
                .sheet(item: sheetBinding) { entry in
                    modalContent(for: entry, isTop: session.navigation.activeFullScreenCover == nil)
                }
        }
        .sheet(item: fullScreenCoverBinding) { entry in
            modalContent(for: entry, isTop: true)
        }
        #else
        stackView
            .sheet(item: sheetBinding) { entry in
                modalContent(for: entry, isTop: session.navigation.activeFullScreenCover == nil)
            }
            .fullScreenCover(item: fullScreenCoverBinding) { entry in
                modalContent(for: entry, isTop: true)
            }
        #endif
    }

    private var stackView: some View {
        SwiftUI.NavigationStack(path: pathBinding) {
            rootContent
                .navigationDestination(for: NavigationCoordinator.StackEntry.self) { entry in
                    destinationContent(for: entry)
                }
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        SwiftUI.Group {
            if isRootActive {
                node.childrenViews()
            } else if let rootKey = session.navigation.rootEntry?.id,
                      let snapshot = session.navigation.snapshot(for: rootKey)
            {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: stackID)
            } else {
                node.childrenViews()
            }
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
    }

    @ViewBuilder
    private func destinationContent(for entry: NavigationCoordinator.StackEntry) -> some View {
        SwiftUI.Group {
            if isEntryActive(entry) {
                node.childrenViews()
            } else if let snapshot = session.navigation.snapshot(for: entry.id) {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: stackID)
            } else {
                node.childrenViews()
            }
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
    }

    @ViewBuilder
    private func modalContent(for entry: NavigationCoordinator.StackEntry, isTop: Bool) -> some View {
        SwiftUI.Group {
            if isTop {
                node.childrenViews()
            } else if let snapshot = session.navigation.snapshot(for: entry.id) {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: stackID)
            } else {
                node.childrenViews()
            }
        }
        .fyreSessionEnvironment(session, namespace: fyreNamespace)
    }
}

/// Renders a frozen `FyreNodeSnapshot` while avoiding nested `NavigationStack` duplication.
private struct FrozenNavigationSnapshotView: View {
    let snapshot: FyreNodeSnapshot
    let preferredStackID: String?

    var body: some View {
        let frozenRoot = snapshot.toFyreNode()
        SwiftUI.Group {
            if let stackNode = Self.findNavigationStack(in: frozenRoot, preferredID: preferredStackID) {
                stackNode.childrenViews()
            } else {
                NodeView(node: frozenRoot)
            }
        }
        .allowsHitTesting(false)
    }

    @MainActor
    private static func findNavigationStack(in node: FyreNode, preferredID: String?) -> FyreNode? {
        if let preferredID, let exactMatch = searchNavigationStack(in: node, matchingID: preferredID) {
            return exactMatch
        }
        return searchNavigationStack(in: node, matchingID: nil)
    }

    @MainActor
    private static func searchNavigationStack(in node: FyreNode, matchingID: String?) -> FyreNode? {
        if node.tagName == "NavigationStack" {
            if matchingID == nil || node.attributeValue(for: "id") == matchingID {
                return node
            }
        }
        for child in node.children {
            if let match = searchNavigationStack(in: child, matchingID: matchingID) {
                return match
            }
        }
        return nil
    }
}

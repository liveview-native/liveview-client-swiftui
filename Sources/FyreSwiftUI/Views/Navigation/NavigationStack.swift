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
                navigation: session.navigation,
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

/// Hosts `SwiftUI.NavigationStack` bound directly via `@Bindable` to
/// `NavigationCoordinator` (`$navigation.path`, `$navigation.activeSheet`,
/// `$navigation.activeFullScreenCover`) with zero intermediate `@State` mirrors
/// or `.onChange` sync hops.
private struct AttachedNavigationStackView: View {
    let session: FyreTabSession
    @Bindable var navigation: NavigationCoordinator
    let preferredStackID: String?
    let fallbackNode: FyreNode
    let fyreNamespace: Namespace.ID?

    var body: some View {
        #if os(macOS)
        SwiftUI.Group {
            stackView
                .sheet(item: $navigation.activeSheet) { entry in
                    NavigationModalView(
                        entry: entry,
                        isTop: navigation.activeFullScreenCover == nil,
                        preferredStackID: preferredStackID,
                        fallbackNode: fallbackNode
                    )
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
        }
        .sheet(item: $navigation.activeFullScreenCover) { entry in
            NavigationModalView(
                entry: entry,
                isTop: true,
                preferredStackID: preferredStackID,
                fallbackNode: fallbackNode
            )
            .fyreSessionEnvironment(session, namespace: fyreNamespace)
        }
        #else
        stackView
            .sheet(item: $navigation.activeSheet) { entry in
                NavigationModalView(
                    entry: entry,
                    isTop: navigation.activeFullScreenCover == nil,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
            .fullScreenCover(item: $navigation.activeFullScreenCover) { entry in
                NavigationModalView(
                    entry: entry,
                    isTop: true,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
            }
        #endif
    }

    private var stackView: some View {
        SwiftUI.NavigationStack(path: $navigation.path) {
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

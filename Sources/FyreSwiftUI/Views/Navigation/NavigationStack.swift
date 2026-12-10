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
            let _ = FyreDiagnostics.emit(
                severity: .warning,
                category: .environment,
                code: "FYRE-ENV-001",
                message: "<NavigationStack> rendered without FyreTabSession in SwiftUI environment — falling back to static children.",
                hint: "Host this view inside FyreView or attach .fyreSessionEnvironment(session).",
                node: node,
                dedupeKey: "navstack-no-session:\(node.id)"
            )
            node.childrenViews()
        }
    }
}

/// Hosts `SwiftUI.NavigationStack` bound directly via `@Bindable` to
/// `NavigationCoordinator.path`. Modal sheets and full-screen covers are
/// presented at the `FyreView` host level so they present reliably on macOS
/// and iOS even when `NavigationStack` has pushed destinations (`path.count > 0`)
/// or when a document has no `<NavigationStack>` wrapper.
private struct AttachedNavigationStackView: View {
    let session: FyreTabSession
    @Bindable var navigation: NavigationCoordinator
    let preferredStackID: String?
    let fallbackNode: FyreNode
    let fyreNamespace: Namespace.ID?

    var body: some View {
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
    @Environment(\.fyreNamespace) private var fyreNamespace

    var body: some View {
        if let session {
            let isTopDestination = session.navigation.path.last?.id == entry.id
            let isEntryActive = isTopDestination
                && session.navigation.activeSheet == nil
                && session.navigation.activeFullScreenCover == nil

            let sheetBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: { isTopDestination ? session.navigation.activeSheet : nil },
                set: { newValue in
                    if session.navigation.path.last?.id == entry.id {
                        session.navigation.activeSheet = newValue
                    }
                }
            )

            let coverBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: { isTopDestination ? session.navigation.activeFullScreenCover : nil },
                set: { newValue in
                    if session.navigation.path.last?.id == entry.id {
                        session.navigation.activeFullScreenCover = newValue
                    }
                }
            )

            let destinationContent = SwiftUI.Group {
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
            }

            #if os(macOS)
            destinationContent
                .onAppear {
                    session.noteDestinationMounted(entryID: entry.id)
                }
                .onDisappear {
                    session.noteDestinationUnmounted(entryID: entry.id)
                }
                .sheet(item: sheetBinding) { modalEntry in
                    FyreNavigationModalContentView(
                        entry: modalEntry,
                        isTop: session.navigation.activeFullScreenCover == nil
                    )
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
                .background(
                    SwiftUI.Color.clear
                        .sheet(item: coverBinding) { modalEntry in
                            FyreNavigationModalContentView(entry: modalEntry, isTop: true)
                                .fyreSessionEnvironment(session, namespace: fyreNamespace)
                        }
                )
            #else
            destinationContent
                .onAppear {
                    session.noteDestinationMounted(entryID: entry.id)
                }
                .onDisappear {
                    session.noteDestinationUnmounted(entryID: entry.id)
                }
                .sheet(item: sheetBinding) { modalEntry in
                    FyreNavigationModalContentView(
                        entry: modalEntry,
                        isTop: session.navigation.activeFullScreenCover == nil
                    )
                    .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
                .fullScreenCover(item: coverBinding) { modalEntry in
                    FyreNavigationModalContentView(entry: modalEntry, isTop: true)
                        .fyreSessionEnvironment(session, namespace: fyreNamespace)
                }
            #endif
        } else {
            fallbackNode.childrenViews()
        }
    }
}

/// Renders the active modal sheet or full-screen cover document from `session.store.root`
/// (unwrapping any enclosing `<NavigationStack>` so modals never nest duplicate navigation stacks).
struct FyreNavigationModalContentView: View {
    let entry: NavigationCoordinator.StackEntry
    let isTop: Bool

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    var body: some View {
        if let session {
            let isStillPresented =
                session.navigation.activeSheet?.id == entry.id
                || session.navigation.activeFullScreenCover?.id == entry.id
            if isTop && isStillPresented, let root = session.store.root {
                SwiftUI.Group {
                    if let stackNode = NavigationStackLookup.find(in: root, preferredID: nil) {
                        stackNode.childrenViews()
                    } else {
                        NodeView(node: root)
                    }
                }
                .onAppear {
                    session.noteModalMounted(entryID: entry.id)
                }
                .onDisappear {
                    session.noteModalUnmounted(entryID: entry.id)
                }
            } else if let snapshot = session.navigation.snapshot(for: entry.id) {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: nil)
            } else {
                SwiftUI.EmptyView()
            }
        } else {
            SwiftUI.EmptyView()
        }
    }
}

/// Renders a frozen `FyreNodeSnapshot` while avoiding nested `NavigationStack` duplication.
struct FrozenNavigationSnapshotView: View {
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
        .environment(\.fyreIsFrozenSnapshot, true)
        .allowsHitTesting(false)
    }
}

enum NavigationStackLookup {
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

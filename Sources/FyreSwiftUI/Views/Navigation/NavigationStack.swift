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
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var resolvedNamespace: Namespace.ID? {
        fyreNamespace ?? fyreContext.namespace
    }

    private var stackID: String? {
        node.attributeValue(for: "id")
    }

    var body: some View {
        if let activeSession {
            AttachedNavigationStackView(
                session: activeSession,
                navigation: activeSession.navigation,
                preferredStackID: stackID,
                fallbackNode: node,
                fyreNamespace: resolvedNamespace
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
                dedupeKey: "navstack-no-session:\(node.id)",
                deferSessionRecord: true
            )
            node.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}

/// Hosts `SwiftUI.NavigationStack` bound directly via `@Bindable` to
/// `NavigationCoordinator.path`.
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

/// Renders the live document inside a `NavigationStack` root or destination.
///
/// - If `session.store.root` contains a matching `<NavigationStack>`, renders its children
///   (applying `liveStack.style` only when `liveStack.id != fallbackNode.id` so style modifiers
///   are never duplicated on top of the enclosing `NodeView` wrapper).
/// - If `session.store.root` exists without a matching `<NavigationStack>`, renders `NodeView(node: root)`
///   instead of falling back to a stale `fallbackNode`.
private struct LiveNavigationDocumentView: View {
    let session: FyreTabSession
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(\.fyreContext) private var fyreContext

    var body: some View {
        if let root = session.store.root {
            if let liveStack = NavigationStackLookup.find(in: root, preferredID: preferredStackID) {
                if liveStack.id != fallbackNode.id {
                    StyledNavigationStackContent(
                        node: liveStack,
                        session: session,
                        fyreContext: fyreContext
                    )
                    .environment(\.fyreStackAxis, nil)
                } else {
                    liveStack.childrenViews()
                        .environment(\.fyreStackAxis, nil)
                }
            } else {
                NodeView(node: root)
                    .environment(\.fyreStackAxis, nil)
            }
        } else {
            fallbackNode.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}

/// Renders an unwrapped `<NavigationStack>`'s children with its `style="..."` modifiers
/// applied cleanly (used inside modals, frozen snapshots, and mismatched live stack nodes
/// where no outer `NodeView` wraps `node`).
private struct StyledNavigationStackContent: View {
    let node: FyreNode
    let session: FyreTabSession?
    let fyreContext: FyreRenderContext

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?

    private var activeParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? session?.engine.modifierParser
    }

    var body: some View {
        let boundContext = fyreContext.isAttached
            ? fyreContext.withNode(node)
            : FyreRenderContext(session: session, node: node, namespace: fyreContext.namespace)

        if let style = node.style, !style.isEmpty, let parser = activeParser {
            let parsed = parser.parse(style)
            let _ = FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: session)
            SwiftUI.Group {
                node.childrenViews()
            }
            .modifier(parsed.allAsViewModifiers)
            .environment(node)
            .environment(\.fyreContext, boundContext)
        } else {
            node.childrenViews()
                .environment(node)
                .environment(\.fyreContext, boundContext)
        }
    }
}

private struct NavigationRootContentView: View {
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    var body: some View {
        if let activeSession {
            let isRootActive = activeSession.navigation.path.isEmpty
                && activeSession.navigation.activeSheet == nil
                && activeSession.navigation.activeFullScreenCover == nil
            let rootKey = activeSession.navigation.rootEntry?.id
            let isRootCommitted = activeSession.navigation.activeCommittedEntryKey == nil
                || rootKey == nil
                || activeSession.navigation.activeCommittedEntryKey == rootKey
            if isRootActive && isRootCommitted {
                LiveNavigationDocumentView(
                    session: activeSession,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
            } else if let rootKey,
                      let snapshot = activeSession.navigation.snapshot(for: rootKey)
            {
                FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: preferredStackID)
            } else if isRootActive {
                LiveNavigationDocumentView(
                    session: activeSession,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
            } else {
                // Never render live session.store.root for an inactive background screen.
                SwiftUI.Color.clear
            }
        } else {
            fallbackNode.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}

private struct NavigationDestinationContentView: View {
    let entry: NavigationCoordinator.StackEntry
    let preferredStackID: String?
    let fallbackNode: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var resolvedNamespace: Namespace.ID? {
        fyreNamespace ?? fyreContext.namespace
    }

    var body: some View {
        if let activeSession {
            // Read observable navigation properties synchronously so SwiftUI tracks updates.
            let _ = activeSession.navigation.path
            let activeSheet = activeSession.navigation.activeSheet
            let activeCover = activeSession.navigation.activeFullScreenCover
            let isTopDestination = activeSession.navigation.path.last?.id == entry.id
            let isEntryActive = isTopDestination
                && activeSheet == nil
                && activeCover == nil

            let sheetBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: { isTopDestination ? activeSession.navigation.activeSheet : nil },
                set: { newValue in
                    if activeSession.navigation.path.last?.id == entry.id {
                        activeSession.navigation.activeSheet = newValue
                    }
                }
            )

            // Present fullScreenCover / macOS cover sheet on the outer destination ONLY when
            // no sheet is active; when a sheet IS active, nest the cover inside the sheet content
            // so SwiftUI/UIKit never drops simultaneous sibling modal presentations.
            let outerCoverBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: {
                    (isTopDestination && activeSession.navigation.activeSheet == nil)
                        ? activeSession.navigation.activeFullScreenCover
                        : nil
                },
                set: { newValue in
                    if activeSession.navigation.path.last?.id == entry.id,
                       activeSession.navigation.activeSheet == nil
                    {
                        activeSession.navigation.activeFullScreenCover = newValue
                    }
                }
            )

            let nestedCoverBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: {
                    (isTopDestination && activeSession.navigation.activeSheet != nil)
                        ? activeSession.navigation.activeFullScreenCover
                        : nil
                },
                set: { newValue in
                    if activeSession.navigation.path.last?.id == entry.id,
                       activeSession.navigation.activeSheet != nil
                    {
                        activeSession.navigation.activeFullScreenCover = newValue
                    }
                }
            )

            let isEntryCommitted = activeSession.navigation.activeCommittedEntryKey == nil
                || activeSession.navigation.activeCommittedEntryKey == entry.id

            let destinationContent = SwiftUI.Group {
                if isEntryActive && isEntryCommitted {
                    LiveNavigationDocumentView(
                        session: activeSession,
                        preferredStackID: preferredStackID,
                        fallbackNode: fallbackNode
                    )
                } else if let snapshot = activeSession.navigation.snapshot(for: entry.id) {
                    FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: preferredStackID)
                } else if isEntryActive {
                    LiveNavigationDocumentView(
                        session: activeSession,
                        preferredStackID: preferredStackID,
                        fallbackNode: fallbackNode
                    )
                } else {
                    // Never render live session.store.root for an inactive stack entry.
                    SwiftUI.Color.clear
                }
            }

            #if os(macOS)
            destinationContent
                .onAppear {
                    activeSession.noteDestinationMounted(entryID: entry.id)
                }
                .onDisappear {
                    activeSession.noteDestinationUnmounted(entryID: entry.id)
                }
                .sheet(item: sheetBinding) { modalEntry in
                    FyreNavigationModalContentView(
                        entry: modalEntry,
                        isTop: activeSession.navigation.activeFullScreenCover == nil
                    )
                    .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                    .sheet(item: nestedCoverBinding) { coverEntry in
                        FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                            .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                    }
                }
                .background(
                    SwiftUI.Color.clear
                        .sheet(item: outerCoverBinding) { coverEntry in
                            FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                                .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                        }
                )
            #else
            destinationContent
                .onAppear {
                    activeSession.noteDestinationMounted(entryID: entry.id)
                }
                .onDisappear {
                    activeSession.noteDestinationUnmounted(entryID: entry.id)
                }
                .sheet(item: sheetBinding) { modalEntry in
                    FyreNavigationModalContentView(
                        entry: modalEntry,
                        isTop: activeSession.navigation.activeFullScreenCover == nil
                    )
                    .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                    .fullScreenCover(item: nestedCoverBinding) { coverEntry in
                        FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                            .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                    }
                }
                .fullScreenCover(item: outerCoverBinding) { coverEntry in
                    FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                        .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                }
            #endif
        } else {
            fallbackNode.childrenViews()
                .environment(\.fyreStackAxis, nil)
        }
    }
}

/// Renders the active modal sheet or full-screen cover document from `session.store.root`.
///
/// When the modal document contains a `<NavigationStack>`, wraps its children in an isolated
/// unbound `SwiftUI.NavigationStack` so modal `navigationTitle` and toolbar items render properly
/// without binding to the root coordinator's `path`.
struct FyreNavigationModalContentView: View {
    let entry: NavigationCoordinator.StackEntry
    let isTop: Bool

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreNamespace) private var fyreNamespace

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var resolvedNamespace: Namespace.ID? {
        fyreNamespace ?? fyreContext.namespace
    }

    var body: some View {
        SwiftUI.Group {
            if let activeSession {
                let isStillPresented =
                    activeSession.navigation.activeSheet?.id == entry.id
                    || activeSession.navigation.activeFullScreenCover?.id == entry.id
                if isTop && isStillPresented, let root = activeSession.store.root {
                    if let stackNode = NavigationStackLookup.find(in: root, preferredID: nil) {
                        SwiftUI.NavigationStack {
                            StyledNavigationStackContent(
                                node: stackNode,
                                session: activeSession,
                                fyreContext: fyreContext
                            )
                            .environment(\.fyreStackAxis, nil)
                        }
                        .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                    } else {
                        NodeView(node: root)
                            .environment(\.fyreStackAxis, nil)
                    }
                } else if let snapshot = activeSession.navigation.snapshot(for: entry.id) {
                    FrozenNavigationSnapshotView(snapshot: snapshot, preferredStackID: nil)
                } else {
                    SwiftUI.Color.clear
                }
            } else {
                SwiftUI.Color.clear
            }
        }
        .onAppear {
            activeSession?.noteModalMounted(entryID: entry.id)
        }
        .onDisappear {
            activeSession?.noteModalUnmounted(entryID: entry.id)
        }
    }
}

/// Non-observable cache box that materializes a ``FyreNodeSnapshot`` once per unique snapshot
/// so SwiftUI body re-evaluations during navigation transitions do not re-allocate the tree.
@MainActor
final class FrozenSnapshotMaterializer {
    private var cachedSnapshot: FyreNodeSnapshot?
    private var materializedRoot: FyreNode?

    func materialize(_ snapshot: FyreNodeSnapshot) -> FyreNode {
        if let existing = materializedRoot,
           let cachedSnapshot,
           cachedSnapshot.id == snapshot.id,
           cachedSnapshot == snapshot
        {
            return existing
        }
        let built = snapshot.toFyreNode()
        self.cachedSnapshot = snapshot
        self.materializedRoot = built
        return built
    }
}

/// Renders a frozen `FyreNodeSnapshot` while avoiding nested `NavigationStack` duplication
/// and caching the materialized `FyreNode` across view-body re-evaluations.
struct FrozenNavigationSnapshotView: View {
    let snapshot: FyreNodeSnapshot
    let preferredStackID: String?

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext

    @State private var materializer = FrozenSnapshotMaterializer()

    init(snapshot: FyreNodeSnapshot, preferredStackID: String?) {
        self.snapshot = snapshot
        self.preferredStackID = preferredStackID
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    var body: some View {
        let frozenRoot = materializer.materialize(snapshot)
        SwiftUI.Group {
            if let stackNode = NavigationStackLookup.find(in: frozenRoot, preferredID: preferredStackID) {
                StyledNavigationStackContent(
                    node: stackNode,
                    session: activeSession,
                    fyreContext: fyreContext
                )
            } else {
                NodeView(node: frozenRoot)
            }
        }
        .environment(\.fyreStackAxis, nil)
        .environment(\.fyreIsFrozenSnapshot, true)
        .allowsHitTesting(false)
    }
}

enum NavigationStackLookup {
    @MainActor
    static func find(in node: FyreNode, preferredID: String?) -> FyreNode? {
        let normalizedPreferred = preferredID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preferred = normalizedPreferred, !preferred.isEmpty {
            if let exactMatch = search(in: node, matchingID: preferred) {
                return exactMatch
            }
            // When preferredID is specified, only fall back to an anonymous <NavigationStack>
            // (never to one that explicitly declares a different id).
            return searchAnonymous(in: node)
        }
        return search(in: node, matchingID: nil)
    }

    @MainActor
    private static func search(in node: FyreNode, matchingID: String?) -> FyreNode? {
        if node.kind == .element, node.tagName == "NavigationStack" {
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

    @MainActor
    private static func searchAnonymous(in node: FyreNode) -> FyreNode? {
        if node.kind == .element, node.tagName == "NavigationStack" {
            let explicitID = node.attributeValue(for: "id")?.trimmingCharacters(in: .whitespacesAndNewlines)
            if explicitID == nil || explicitID?.isEmpty == true {
                return node
            }
        }
        for child in node.children {
            if let match = searchAnonymous(in: child) {
                return match
            }
        }
        return nil
    }
}

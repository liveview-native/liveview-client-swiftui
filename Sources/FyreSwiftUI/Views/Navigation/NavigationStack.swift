//
//  NavigationStack.swift
//  FyreSwiftUI
//

import FyreBridge
import SwiftUI

extension EnvironmentValues {
    /// Indicates whether a view is hosted inside an engine-coordinated `NavigationStack`
    /// whose path is bound to `[NavigationCoordinator.StackEntry]`.
    @Entry var fyreInsideCoordinatedNavigationStack: Bool = false
}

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
        node.explicitID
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
            .environment(\.fyreInsideCoordinatedNavigationStack, true)
            .navigationDestination(for: NavigationCoordinator.StackEntry.self) { entry in
                NavigationDestinationContentView(
                    entry: entry,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
                .fyreSessionEnvironment(session, namespace: fyreNamespace)
                .environment(\.fyreInsideCoordinatedNavigationStack, true)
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
            if let liveStack = session.store.navigationStackNode(id: preferredStackID) {
                let fallbackIsLive = session.store.node(for: fallbackNode.id) === fallbackNode
                if fallbackIsLive && liveStack !== fallbackNode {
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
/// and `.disabled(node.isDisabled)` applied cleanly without distributing styles across siblings
/// (used inside modals, frozen snapshots, and secondary live stacks where no outer `NodeView` wraps `node`).
private struct StyledNavigationStackContent: View {
    let node: FyreNode
    let session: FyreTabSession?
    let fyreContext: FyreRenderContext

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? session?.engine.modifierParser
    }

    private var resolvedModifierCollection: ModifierCollection {
        guard let style = node.style, !style.isEmpty else {
            return .empty
        }
        let parsed = activeParser?.parse(style) ?? ModifierParser.parseStatic(style)
        FyreDiagnostics.reportModifierIssues(parsed, style: style, on: node, session: session)
        return parsed.allAsViewModifiers
    }

    @ViewBuilder
    private var singleContainerContent: some View {
        let renderable = node.renderableNonTemplateChildren()
        if renderable.count == 1 {
            NodeView(node: renderable[0])
        } else if renderable.isEmpty {
            SwiftUI.EmptyView()
        } else {
            SwiftUI.VStack(spacing: 0) {
                ForEach(FyreNode.disambiguatedChildren(renderable)) { item in
                    NodeView(node: item.node)
                }
            }
        }
    }

    var body: some View {
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot
        let boundContext: FyreRenderContext = if fyreContext.isAttached {
            fyreContext.withNode(node).withFrozenSnapshot(frozen)
        } else {
            FyreRenderContext(
                session: session,
                node: node,
                namespace: fyreContext.namespace,
                isFrozenSnapshot: frozen
            )
        }

        singleContainerContent
            .environment(\.fyreStackAxis, nil)
            .modifier(resolvedModifierCollection)
            .disabled(node.isDisabled)
            .environment(node)
            .environment(\.fyreContext, boundContext)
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
            let frozenSnapshot: FyreNodeSnapshot? = (!isRootActive || !isRootCommitted)
                ? rootKey.flatMap { activeSession.navigation.snapshot(for: $0) }
                : nil
            let showLive = isRootActive && (isRootCommitted || frozenSnapshot == nil)

            if showLive {
                LiveNavigationDocumentView(
                    session: activeSession,
                    preferredStackID: preferredStackID,
                    fallbackNode: fallbackNode
                )
            } else if let frozenSnapshot {
                FrozenNavigationSnapshotView(snapshot: frozenSnapshot, preferredStackID: preferredStackID)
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
            // Read observable navigation & mount-state properties synchronously so SwiftUI tracks updates.
            let _ = activeSession.navigation.path
            let activeSheet = activeSession.navigation.activeSheet
            let activeCover = activeSession.navigation.activeFullScreenCover
            let isMounted = activeSession.isDestinationMounted(entry.id)
            let isTopDestination = activeSession.navigation.path.last?.id == entry.id
            // Gate modal ownership strictly on `isDestinationMounted(entry.id)` so ownership
            // with `FyreSessionModalHost` (`!session.hasMountedDestination`) is mutually exclusive.
            let ownsModals = isMounted && isTopDestination
            let isEntryActive = isTopDestination
                && activeSheet == nil
                && activeCover == nil

            let sheetBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: { ownsModals ? activeSession.navigation.activeSheet : nil },
                set: { newValue in
                    if activeSession.isDestinationMounted(entry.id),
                       activeSession.navigation.path.last?.id == entry.id
                    {
                        activeSession.navigation.activeSheet = newValue
                    }
                }
            )

            // Present fullScreenCover / macOS cover sheet on the outer destination ONLY when
            // no sheet is active; when a sheet IS active, nest the cover inside the sheet content
            // so SwiftUI/UIKit never drops simultaneous sibling modal presentations.
            let outerCoverBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: {
                    (ownsModals && activeSession.navigation.activeSheet == nil)
                        ? activeSession.navigation.activeFullScreenCover
                        : nil
                },
                set: { newValue in
                    if activeSession.isDestinationMounted(entry.id),
                       activeSession.navigation.path.last?.id == entry.id,
                       activeSession.navigation.activeSheet == nil
                    {
                        activeSession.navigation.activeFullScreenCover = newValue
                    }
                }
            )

            let nestedCoverBinding = Binding<NavigationCoordinator.StackEntry?>(
                get: {
                    (ownsModals && activeSession.navigation.activeSheet != nil)
                        ? activeSession.navigation.activeFullScreenCover
                        : nil
                },
                set: { newValue in
                    if activeSession.isDestinationMounted(entry.id),
                       activeSession.navigation.path.last?.id == entry.id,
                       activeSession.navigation.activeSheet != nil
                    {
                        activeSession.navigation.activeFullScreenCover = newValue
                    }
                }
            )

            let isEntryCommitted = activeSession.navigation.activeCommittedEntryKey == nil
                || activeSession.navigation.activeCommittedEntryKey == entry.id
            let frozenSnapshot: FyreNodeSnapshot? = (!isEntryActive || !isEntryCommitted)
                ? activeSession.navigation.snapshot(for: entry.id)
                : nil
            let showLive = isEntryActive && (isEntryCommitted || frozenSnapshot == nil)

            let destinationContent = SwiftUI.Group {
                if showLive {
                    LiveNavigationDocumentView(
                        session: activeSession,
                        preferredStackID: preferredStackID,
                        fallbackNode: fallbackNode
                    )
                } else if let frozenSnapshot {
                    FrozenNavigationSnapshotView(snapshot: frozenSnapshot, preferredStackID: preferredStackID)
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
                    .environment(\.fyreInsideCoordinatedNavigationStack, false)
                    .environment(\.fyreZOrder, 1_800_000_000)
                    .modifier(
                        FyreDialogPresenter(
                            session: activeSession,
                            isActiveHost: activeSession.navigation.activeFullScreenCover == nil
                        )
                    )
                    .sheet(item: nestedCoverBinding) { coverEntry in
                        FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                            .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                            .environment(\.fyreInsideCoordinatedNavigationStack, false)
                            .environment(\.fyreZOrder, 1_950_000_000)
                            .modifier(FyreDialogPresenter(session: activeSession, isActiveHost: true))
                    }
                }
                .background(
                    SwiftUI.Color.clear
                        .sheet(item: outerCoverBinding) { coverEntry in
                            FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                                .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                                .environment(\.fyreInsideCoordinatedNavigationStack, false)
                                .environment(\.fyreZOrder, 1_800_000_000)
                                .modifier(FyreDialogPresenter(session: activeSession, isActiveHost: true))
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
                    .environment(\.fyreInsideCoordinatedNavigationStack, false)
                    .environment(\.fyreZOrder, 1_800_000_000)
                    .modifier(
                        FyreDialogPresenter(
                            session: activeSession,
                            isActiveHost: activeSession.navigation.activeFullScreenCover == nil
                        )
                    )
                    .fullScreenCover(item: nestedCoverBinding) { coverEntry in
                        FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                            .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                            .environment(\.fyreInsideCoordinatedNavigationStack, false)
                            .environment(\.fyreZOrder, 1_950_000_000)
                            .modifier(FyreDialogPresenter(session: activeSession, isActiveHost: true))
                    }
                }
                .fullScreenCover(item: outerCoverBinding) { coverEntry in
                    FyreNavigationModalContentView(entry: coverEntry, isTop: true)
                        .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                        .environment(\.fyreInsideCoordinatedNavigationStack, false)
                        .environment(\.fyreZOrder, 1_800_000_000)
                        .modifier(FyreDialogPresenter(session: activeSession, isActiveHost: true))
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

    @AccessibilityFocusState private var modalAccessibilityFocus: FyreNodeID?
    @State private var hasAppearedInLiveScene: Bool = false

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
                let isModalCommitted = activeSession.navigation.activeCommittedEntryKey == nil
                    || activeSession.navigation.activeCommittedEntryKey == entry.id
                if isTop && isStillPresented && isModalCommitted, let root = activeSession.store.root {
                    if let stackNode = activeSession.store.navigationStackNode(id: nil) {
                        SwiftUI.NavigationStack {
                            StyledNavigationStackContent(
                                node: stackNode,
                                session: activeSession,
                                fyreContext: fyreContext
                            )
                            .environment(\.fyreStackAxis, nil)
                        }
                        .fyreSessionEnvironment(activeSession, namespace: resolvedNamespace)
                        .environment(\.fyreAccessibilityFocus, hasAppearedInLiveScene ? $modalAccessibilityFocus : nil)
                        .environment(\.fyreInsideCoordinatedNavigationStack, false)
                    } else {
                        NodeView(node: root)
                            .environment(\.fyreAccessibilityFocus, hasAppearedInLiveScene ? $modalAccessibilityFocus : nil)
                            .environment(\.fyreStackAxis, nil)
                            .environment(\.fyreInsideCoordinatedNavigationStack, false)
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
            if !hasAppearedInLiveScene {
                hasAppearedInLiveScene = true
            }
            activeSession?.noteModalMounted(entryID: entry.id)
            if isTop, let focusID = activeSession?.store.focusedNodeID {
                modalAccessibilityFocus = focusID
            }
        }
        .onChange(of: activeSession?.store.focusedNodeID) { _, newFocus in
            guard isTop, activeSession?.activeDialog == nil else { return }
            if modalAccessibilityFocus != newFocus {
                modalAccessibilityFocus = newFocus
            }
        }
        .onChange(of: modalAccessibilityFocus) { _, newFocus in
            guard isTop, let activeSession, activeSession.activeDialog == nil else { return }
            if newFocus != activeSession.pendingFocusNodeID && newFocus != activeSession.store.focusedNodeID {
                activeSession.setFocus(newFocus)
            }
        }
        .onDisappear {
            activeSession?.noteModalUnmounted(entryID: entry.id)
        }
    }
}

/// Non-observable cache box that materializes a ``FyreNodeSnapshot`` once per unique
/// `snapshot.captureID` (O(1) cache hit) and caches the resolved `<NavigationStack>` node,
/// iteratively unlinking superseded detached subtrees before replacement.
@MainActor
final class FrozenSnapshotMaterializer {
    private var cachedCaptureID: UInt64?
    private var materializedRoot: FyreNode?
    private var cachedPreferredStackID: String?
    private var hasCachedStackNode: Bool = false
    private var cachedStackNode: FyreNode?

    func materialize(_ snapshot: FyreNodeSnapshot) -> FyreNode {
        if let existing = materializedRoot,
           cachedCaptureID == snapshot.captureID
        {
            return existing
        }
        materializedRoot?.unlinkSubtreeIteratively()
        let built = snapshot.toFyreNode()
        cachedCaptureID = snapshot.captureID
        materializedRoot = built
        cachedPreferredStackID = nil
        hasCachedStackNode = false
        cachedStackNode = nil
        return built
    }

    func clear() {
        materializedRoot?.unlinkSubtreeIteratively()
        materializedRoot = nil
        cachedCaptureID = nil
        cachedPreferredStackID = nil
        hasCachedStackNode = false
        cachedStackNode = nil
    }

    func resolvedStackNode(
        for snapshot: FyreNodeSnapshot,
        preferredID: String?
    ) -> (root: FyreNode, stackNode: FyreNode?) {
        let root = materialize(snapshot)
        let normalizedPreferred = preferredID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasCachedStackNode && cachedPreferredStackID == normalizedPreferred {
            return (root, cachedStackNode)
        }
        let resolved = NavigationStackLookup.find(in: root, preferredID: normalizedPreferred)
        cachedPreferredStackID = normalizedPreferred
        cachedStackNode = resolved
        hasCachedStackNode = true
        return (root, resolved)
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
        let (frozenRoot, stackNode) = materializer.resolvedStackNode(
            for: snapshot,
            preferredID: preferredStackID
        )
        let frozenContext = fyreContext.withFrozenSnapshot(true)

        SwiftUI.Group {
            if let stackNode {
                StyledNavigationStackContent(
                    node: stackNode,
                    session: activeSession,
                    fyreContext: frozenContext
                )
            } else {
                NodeView(node: frozenRoot)
            }
        }
        .environment(\.fyreStackAxis, nil)
        .environment(\.fyreIsFrozenSnapshot, true)
        .environment(\.fyreContext, frozenContext)
        .allowsHitTesting(false)
        .onDisappear {
            materializer.clear()
        }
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
    private static func search(in root: FyreNode, matchingID: String?) -> FyreNode? {
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element, current.tagName == "NavigationStack" {
                if matchingID == nil {
                    return current
                }
                let trimmedID = current.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedID == matchingID {
                    return current
                }
            }
            let children = current.children
            if !children.isEmpty {
                for child in children.reversed() {
                    stack.append(child)
                }
            }
        }
        return nil
    }

    @MainActor
    private static func searchAnonymous(in root: FyreNode) -> FyreNode? {
        var stack: [FyreNode] = [root]
        while let current = stack.popLast() {
            if current.kind == .element, current.tagName == "NavigationStack" {
                let trimmedID = current.explicitID?.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedID == nil || trimmedID?.isEmpty == true {
                    return current
                }
            }
            let children = current.children
            if !children.isEmpty {
                for child in children.reversed() {
                    stack.append(child)
                }
            }
        }
        return nil
    }
}

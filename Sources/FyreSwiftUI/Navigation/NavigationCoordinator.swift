import Foundation
import Observation
import os
import FyreBridge

/// Synchronizes SwiftUI navigation state (`NavigationStack`, sheets, and
/// full-screen covers) with engine-driven ``FyreNavigationEvent`` transitions
/// and caches bounded LRU ``FyreNodeSnapshot``s for smooth swipe-back animations.
@Observable
@MainActor
public final class NavigationCoordinator {
    private static let logger = Logger(subsystem: "FyreSwiftUI", category: "Navigation")

    /// Represents a single entry in the native navigation hierarchy.
    ///
    /// Equality and hashing use only the stable ``id`` so metadata updates such as
    /// `sameDocumentReplace` updating `url` or `title` never tear down mounted SwiftUI
    /// `NavigationStack` destinations or modals.
    public struct StackEntry: Identifiable, Hashable, Sendable {
        public let id: String
        public let entryIndex: Int
        public let url: URL
        public var title: String?
        public let presentationHint: FyrePresentationHint?

        public init(
            id: String,
            entryIndex: Int,
            url: URL,
            title: String? = nil,
            presentationHint: FyrePresentationHint? = nil
        ) {
            self.id = id
            self.entryIndex = entryIndex
            self.url = url
            self.title = title
            self.presentationHint = presentationHint
        }

        public static func == (lhs: StackEntry, rhs: StackEntry) -> Bool {
            lhs.id == rhs.id
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
    }

    /// Entries pushed onto `NavigationStack` after ``rootEntry``.
    public var path: [StackEntry] = [] {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            let popCount = oldValue.count - path.count
            guard popCount > 0 else { return }
            let poppedFromIndex = oldValue.last?.entryIndex ?? currentEntryIndex
            lastUserPoppedEntryKey = oldValue.last?.id
            if let newTop = path.last {
                currentEntryIndex = newTop.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            } else {
                currentEntryIndex = max(0, currentEntryIndex - popCount)
            }
            let historySteps = max(popCount, poppedFromIndex - currentEntryIndex)
            pendingUserPopTargetIndex = currentEntryIndex
            pendingUserPopFromIndex = poppedFromIndex
            onUserPop?(historySteps)
        }
    }

    /// The root entry of the current navigation stack, if loaded.
    public private(set) var rootEntry: StackEntry?

    /// Currently presented modal sheet entry, if any.
    public var activeSheet: StackEntry? {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            guard let dismissed = oldValue, activeSheet == nil else { return }
            var poppedFromIndex = dismissed.entryIndex
            // When dismissing a sheet that owns a nested full-screen cover, dismiss the
            // nested cover as well so it is not left dangling or re-presented on root.
            if let nestedCover = activeFullScreenCover, nestedCover.entryIndex >= dismissed.entryIndex {
                poppedFromIndex = max(poppedFromIndex, nestedCover.entryIndex)
                lastUserPoppedEntryKey = nestedCover.id
                isHandlingUserNavigation = true
                activeFullScreenCover = nil
                isHandlingUserNavigation = false
            } else {
                lastUserPoppedEntryKey = dismissed.id
            }

            if let cover = activeFullScreenCover {
                currentEntryIndex = cover.entryIndex
            } else if let top = path.last {
                currentEntryIndex = top.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            } else {
                currentEntryIndex = max(0, poppedFromIndex - 1)
            }

            let historySteps = max(1, poppedFromIndex - currentEntryIndex)
            pendingUserPopTargetIndex = currentEntryIndex
            pendingUserPopFromIndex = poppedFromIndex
            if historySteps > 1, let onUserPop {
                onUserPop(historySteps)
            } else {
                onUserDismissSheet?()
            }
        }
    }

    /// Currently presented full-screen cover entry, if any.
    public var activeFullScreenCover: StackEntry? {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            guard let dismissed = oldValue, activeFullScreenCover == nil else { return }
            lastUserPoppedEntryKey = dismissed.id
            if let sheet = activeSheet {
                currentEntryIndex = sheet.entryIndex
            } else if let top = path.last {
                currentEntryIndex = top.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            } else {
                currentEntryIndex = max(0, dismissed.entryIndex - 1)
            }
            let historySteps = max(1, dismissed.entryIndex - currentEntryIndex)
            pendingUserPopTargetIndex = currentEntryIndex
            pendingUserPopFromIndex = dismissed.entryIndex
            if historySteps > 1, let onUserPop {
                onUserPop(historySteps)
            } else {
                onUserDismissFullScreenCover?()
            }
        }
    }

    /// The current history entry index reported by the engine.
    public private(set) var currentEntryIndex: Int = 0

    /// The entry key of the most recently committed engine document.
    public private(set) var activeCommittedEntryKey: String?

    /// Observable count of frozen snapshots currently retained in the LRU cache.
    public private(set) var snapshotCount: Int = 0

    /// Maximum number of frozen ``FyreNodeSnapshot``s retained in the LRU cache.
    @ObservationIgnored
    public var maxSnapshots: Int = 16 {
        didSet {
            trimSnapshotsToLimit()
        }
    }

    /// Callback invoked when an external URL should be opened outside the engine.
    @ObservationIgnored
    public var onOpenExternalURL: (@MainActor (URL) -> Void)?

    /// Callback invoked when `window.open` requests a new window/tab.
    @ObservationIgnored
    public var onWindowOpen: (@MainActor (URL) -> Void)?

    /// Callback invoked when the user pops `popCount` entries interactively (e.g. swipe-back or Back button).
    @ObservationIgnored
    public var onUserPop: (@MainActor (Int) -> Void)?

    /// Callback invoked when the user dismisses the active sheet interactively.
    @ObservationIgnored
    public var onUserDismissSheet: (@MainActor () -> Void)?

    /// Callback invoked when the user dismisses the active full-screen cover interactively.
    @ObservationIgnored
    public var onUserDismissFullScreenCover: (@MainActor () -> Void)?

    @ObservationIgnored
    private var snapshotsByKey: [String: FyreNodeSnapshot] = [:]

    @ObservationIgnored
    private var snapshotOrder: [String] = []

    @ObservationIgnored
    private var isApplyingEngineNavigation: Bool = false

    @ObservationIgnored
    private var isHandlingUserNavigation: Bool = false

    @ObservationIgnored
    private var pendingUserPopTargetIndex: Int?

    @ObservationIgnored
    private var pendingUserPopFromIndex: Int?

    @ObservationIgnored
    private var lastUserPoppedEntryKey: String?

    @ObservationIgnored
    private var syntheticKeyCounter: UInt64 = 0

    public init(maxSnapshots: Int = 16) {
        self.maxSnapshots = maxSnapshots
    }

    /// The entry key currently active at the top of the visual hierarchy.
    public var activeEntryKey: String? {
        activeFullScreenCover?.id ?? activeSheet?.id ?? path.last?.id ?? rootEntry?.id
    }

    // MARK: - Engine-Driven Navigation

    /// Processes a navigation event emitted by the engine, capturing a frozen
    /// snapshot of the outgoing document tree before updating the stack.
    public func handleNavigationEvent(_ event: FyreNavigationEvent, currentRoot: FyreNode?) {
        let shouldCapture = maxSnapshots > 0
            && event.kind != .sameDocumentReplace
            && event.presentationHint != .replace
            && event.presentationHint != .popToRoot
        let snapshot = shouldCapture ? currentRoot?.frozenSnapshot() : nil
        handleNavigationEvent(event, outgoingSnapshot: snapshot, outgoingEntryKey: nil)
    }

    /// Processes a navigation event emitted by the engine using a pre-captured
    /// outgoing ``FyreNodeSnapshot`` (useful when `.resetDocument` commits arrive
    /// immediately before the corresponding navigation event).
    public func handleNavigationEvent(
        _ event: FyreNavigationEvent,
        outgoingSnapshot: FyreNodeSnapshot?,
        outgoingEntryKey: String? = nil
    ) {
        isApplyingEngineNavigation = true
        defer { isApplyingEngineNavigation = false }

        let resolvedEntryKey: String
        if event.entryKey.isEmpty {
            let canReuseExistingID: Bool = switch event.kind {
            case .sameDocumentTraverse, .sameDocumentReplace:
                event.presentationHint != .popToRoot
            case .committed:
                event.presentationHint != .popToRoot && event.entryIndex <= currentEntryIndex
            case .sameDocumentPush:
                false
            }
            if canReuseExistingID, let existingID = existingEntryID(at: event.entryIndex) {
                resolvedEntryKey = existingID
            } else {
                syntheticKeyCounter &+= 1
                resolvedEntryKey = "fyre-entry-\(event.entryIndex)-\(syntheticKeyCounter)"
            }
        } else {
            resolvedEntryKey = event.entryKey
        }

        let resolvedOutgoingKey = outgoingEntryKey
            ?? lastUserPoppedEntryKey
            ?? activeCommittedEntryKey
            ?? activeEntryKey
        lastUserPoppedEntryKey = nil

        let shouldStoreOutgoingSnapshot =
            event.kind != .sameDocumentReplace
            && event.presentationHint != .replace
            && event.presentationHint != .popToRoot

        if shouldStoreOutgoingSnapshot,
           let outgoingSnapshot,
           let outgoingKey = resolvedOutgoingKey,
           outgoingKey != resolvedEntryKey
        {
            storeSnapshot(outgoingSnapshot, forKey: outgoingKey)
        } else if event.kind == .sameDocumentReplace || event.presentationHint == .replace,
                  let outgoingKey = resolvedOutgoingKey,
                  outgoingKey != resolvedEntryKey
        {
            evictSnapshot(forKey: outgoingKey)
        }

        let entry = StackEntry(
            id: resolvedEntryKey,
            entryIndex: event.entryIndex,
            url: event.url,
            title: event.title,
            presentationHint: event.presentationHint
        )

        // Suppress intermediate step bounce-backs during a multi-step interactive user pop
        // (e.g. popping 3 levels fires 3 sequential `goBack()` calls whose intermediate
        // responses arrive with `targetIndex < entryIndex < poppedFromIndex`).
        if let targetIndex = pendingUserPopTargetIndex {
            let isIntermediatePopStep: Bool
            if (event.kind == .sameDocumentTraverse || event.kind == .committed),
               entry.presentationHint == nil,
               entry.entryIndex > targetIndex,
               let fromIndex = pendingUserPopFromIndex,
               entry.entryIndex < fromIndex
            {
                isIntermediatePopStep = true
            } else {
                isIntermediatePopStep = false
            }

            if isIntermediatePopStep {
                activeCommittedEntryKey = resolvedEntryKey
                Self.logger.debug(
                    "Suppressed intermediate user-pop step index \(event.entryIndex) while targeting \(targetIndex)"
                )
                return
            }

            if entry.entryIndex <= targetIndex
                || event.kind == .sameDocumentPush
                || event.kind == .sameDocumentReplace
                || entry.presentationHint != nil
                || (pendingUserPopFromIndex.map { entry.entryIndex >= $0 } ?? false)
            {
                pendingUserPopTargetIndex = nil
                pendingUserPopFromIndex = nil
            }
        }

        switch event.kind {
        case .committed:
            applyCommittedOrPush(entry: entry, allowTraversal: true)

        case .sameDocumentPush:
            applyCommittedOrPush(entry: entry, allowTraversal: false)

        case .sameDocumentReplace:
            applyReplace(entry: entry)

        case .sameDocumentTraverse:
            applyTraverse(entry: entry)
        }

        if entry.presentationHint == .popToRoot {
            evictUnreachableSnapshots(keeping: [rootEntry?.id].compactMap { $0 })
        }

        currentEntryIndex = event.entryIndex
        activeCommittedEntryKey = resolvedEntryKey
        Self.logger.debug(
            "Navigation \(event.kind.rawValue, privacy: .public) -> index \(event.entryIndex) (\(event.url.absoluteString, privacy: .public))"
        )
    }

    // MARK: - User-Driven Pop & Modal Dismissal

    /// Handles an interactive user pop (such as swipe-back or Back button tap).
    ///
    /// Ignored while an engine-driven navigation event is being applied so we
    /// never issue duplicate `goBack()` commands to the engine.
    public func handleUserPop(newPathCount: Int, goBackHandler: (Int) -> Void) {
        guard !isApplyingEngineNavigation else { return }

        let clampedCount = max(0, newPathCount)
        let popCount = path.count - clampedCount
        guard popCount > 0 else { return }

        let poppedFromIndex = path.last?.entryIndex ?? currentEntryIndex
        lastUserPoppedEntryKey = path.last?.id

        isHandlingUserNavigation = true
        path.removeLast(popCount)
        isHandlingUserNavigation = false
        if let newTop = path.last {
            currentEntryIndex = newTop.entryIndex
        } else if let root = rootEntry {
            currentEntryIndex = root.entryIndex
        } else {
            currentEntryIndex = max(0, currentEntryIndex - popCount)
        }
        let historySteps = max(popCount, poppedFromIndex - currentEntryIndex)
        pendingUserPopTargetIndex = currentEntryIndex
        pendingUserPopFromIndex = poppedFromIndex

        goBackHandler(historySteps)
    }

    /// Handles user dismissal of the currently presented sheet.
    ///
    /// When the sheet owns a nested full-screen cover, dismisses the nested cover as well.
    public func handleSheetDismissed(goBackHandler: () -> Void) {
        guard !isApplyingEngineNavigation else { return }
        guard let dismissed = activeSheet else { return }

        var poppedFromIndex = dismissed.entryIndex

        isHandlingUserNavigation = true
        activeSheet = nil
        if let nestedCover = activeFullScreenCover, nestedCover.entryIndex >= dismissed.entryIndex {
            poppedFromIndex = max(poppedFromIndex, nestedCover.entryIndex)
            lastUserPoppedEntryKey = nestedCover.id
            activeFullScreenCover = nil
        } else {
            lastUserPoppedEntryKey = dismissed.id
        }
        isHandlingUserNavigation = false

        if let cover = activeFullScreenCover {
            currentEntryIndex = cover.entryIndex
        } else if let top = path.last {
            currentEntryIndex = top.entryIndex
        } else if let root = rootEntry {
            currentEntryIndex = root.entryIndex
        } else {
            currentEntryIndex = max(0, poppedFromIndex - 1)
        }
        pendingUserPopTargetIndex = currentEntryIndex
        pendingUserPopFromIndex = poppedFromIndex

        goBackHandler()
    }

    /// Cancels any pending interactive user-pop suppression state (for example,
    /// when a navigation request triggered by a user pop fails).
    public func cancelPendingUserPop() {
        pendingUserPopTargetIndex = nil
        pendingUserPopFromIndex = nil
        lastUserPoppedEntryKey = nil
    }

    /// Handles user dismissal of the currently presented full-screen cover.
    public func handleFullScreenCoverDismissed(goBackHandler: () -> Void) {
        guard !isApplyingEngineNavigation else { return }
        guard let dismissed = activeFullScreenCover else { return }

        lastUserPoppedEntryKey = dismissed.id

        isHandlingUserNavigation = true
        activeFullScreenCover = nil
        isHandlingUserNavigation = false
        if let sheet = activeSheet {
            currentEntryIndex = sheet.entryIndex
        } else if let top = path.last {
            currentEntryIndex = top.entryIndex
        } else if let root = rootEntry {
            currentEntryIndex = root.entryIndex
        }
        pendingUserPopTargetIndex = currentEntryIndex
        pendingUserPopFromIndex = dismissed.entryIndex

        goBackHandler()
    }

    // MARK: - Snapshot Cache

    /// Retrieves a cached frozen snapshot for `entryKey` without mutating cache order
    /// (strictly read-only and safe to call from SwiftUI `View.body`).
    public func snapshot(for entryKey: String) -> FyreNodeSnapshot? {
        snapshotsByKey[entryKey]
    }

    /// Evicts all retained snapshots (for example, in response to memory pressure).
    public func evictAllSnapshots() {
        snapshotsByKey.removeAll()
        snapshotOrder.removeAll()
        syncSnapshotCount()
    }

    /// Resets all navigation stack state, active modals, and cached snapshots.
    public func reset() {
        isApplyingEngineNavigation = true
        defer { isApplyingEngineNavigation = false }

        path.removeAll()
        rootEntry = nil
        activeSheet = nil
        activeFullScreenCover = nil
        currentEntryIndex = 0
        activeCommittedEntryKey = nil
        pendingUserPopTargetIndex = nil
        pendingUserPopFromIndex = nil
        lastUserPoppedEntryKey = nil
        evictAllSnapshots()
    }

    // MARK: - Private Transition Helpers

    private func existingEntryID(at entryIndex: Int) -> String? {
        if let cover = activeFullScreenCover, cover.entryIndex == entryIndex {
            return cover.id
        }
        if let sheet = activeSheet, sheet.entryIndex == entryIndex {
            return sheet.id
        }
        if let match = path.last(where: { $0.entryIndex == entryIndex }) {
            return match.id
        }
        if let root = rootEntry, root.entryIndex == entryIndex {
            return root.id
        }
        return nil
    }

    private func applyCommittedOrPush(entry: StackEntry, allowTraversal: Bool) {
        if entry.presentationHint == .popToRoot {
            activeSheet = nil
            activeFullScreenCover = nil
            path.removeAll()
            rootEntry = entry
            return
        }

        // Check backward traversal BEFORE modal presentation branches so a backward `.committed`
        // returning to an earlier `.sheet` / `.fullScreenCover` trims newer `path` entries first.
        if rootEntry != nil && allowTraversal && entry.entryIndex < currentEntryIndex {
            applyTraverse(entry: entry)
            return
        }

        switch entry.presentationHint {
        case .sheet:
            if rootEntry == nil {
                rootEntry = entry
            } else {
                activeFullScreenCover = nil
                activeSheet = entry
            }
            return

        case .fullScreenCover:
            if rootEntry == nil {
                rootEntry = entry
            } else {
                activeFullScreenCover = entry
            }
            return

        case .popToRoot:
            activeSheet = nil
            activeFullScreenCover = nil
            path.removeAll()
            rootEntry = entry
            return

        case .replace:
            replaceActiveEntry(with: entry)
            return

        case .push, .none:
            break
        }

        guard let existingRoot = rootEntry else {
            rootEntry = entry
            return
        }

        if allowTraversal && entry.entryIndex == currentEntryIndex {
            if existingRoot.id == entry.id && path.isEmpty && activeSheet == nil && activeFullScreenCover == nil {
                rootEntry = entry
            } else {
                replaceActiveEntry(with: entry)
            }
            return
        }

        activeSheet = nil
        activeFullScreenCover = nil
        appendOrUpdatePath(entry)
    }

    private func applyReplace(entry: StackEntry) {
        switch entry.presentationHint {
        case .sheet:
            if rootEntry == nil {
                rootEntry = entry
            } else {
                activeFullScreenCover = nil
                activeSheet = entry
            }
        case .fullScreenCover:
            if rootEntry == nil {
                rootEntry = entry
            } else {
                activeFullScreenCover = entry
            }
        case .popToRoot:
            activeSheet = nil
            activeFullScreenCover = nil
            path.removeAll()
            rootEntry = entry
        case .replace, .push, .none:
            replaceActiveEntry(with: entry)
        }
    }

    private func applyTraverse(entry: StackEntry) {
        if entry.presentationHint == .popToRoot {
            activeSheet = nil
            activeFullScreenCover = nil
            path.removeAll()
            rootEntry = entry
            return
        }

        if entry.entryIndex < currentEntryIndex {
            // Backward traversal (e.g. history.back() or history.go(-N)):
            // dismiss modals and pop stack entries newer than target entryIndex.
            if let cover = activeFullScreenCover, cover.entryIndex > entry.entryIndex {
                activeFullScreenCover = nil
            }
            if let sheet = activeSheet, sheet.entryIndex > entry.entryIndex {
                activeSheet = nil
            }

            path.removeAll { $0.entryIndex > entry.entryIndex }

            if let cover = activeFullScreenCover, cover.entryIndex == entry.entryIndex {
                if cover.id != entry.id || cover.url != entry.url || cover.title != entry.title {
                    activeFullScreenCover = entry
                }
            } else if let sheet = activeSheet, sheet.entryIndex == entry.entryIndex {
                if sheet.id != entry.id || sheet.url != entry.url || sheet.title != entry.title {
                    activeSheet = entry
                }
            } else if let last = path.last, last.entryIndex == entry.entryIndex {
                // Avoid replacing an already-mounted stack destination when only
                // presentationHint metadata differs (e.g. returning from a sheet),
                // so SwiftUI NavigationStack does not tear down and re-push the view.
                if last.id != entry.id || last.url != entry.url || last.title != entry.title {
                    path[path.count - 1] = entry
                }
            } else if let root = rootEntry, entry.entryIndex <= root.entryIndex {
                if root.id != entry.id || root.url != entry.url || root.title != entry.title {
                    rootEntry = entry
                }
            } else if rootEntry == nil {
                rootEntry = entry
            } else {
                // Entry sits between root and previously popped entries.
                switch entry.presentationHint {
                case .sheet:
                    activeFullScreenCover = nil
                    activeSheet = entry
                case .fullScreenCover:
                    activeFullScreenCover = entry
                default:
                    appendOrUpdatePath(entry)
                }
            }
        } else if entry.entryIndex > currentEntryIndex {
            // Forward traversal (e.g. history.forward() or history.go(+N)).
            switch entry.presentationHint {
            case .sheet:
                activeFullScreenCover = nil
                activeSheet = entry
            case .fullScreenCover:
                activeFullScreenCover = entry
            case .replace:
                replaceActiveEntry(with: entry)
            case .popToRoot:
                activeSheet = nil
                activeFullScreenCover = nil
                path.removeAll()
                rootEntry = entry
            case .push, .none:
                activeSheet = nil
                activeFullScreenCover = nil
                if rootEntry == nil {
                    rootEntry = entry
                } else {
                    appendOrUpdatePath(entry)
                }
            }
        } else {
            // Same index traversal: update metadata in place.
            replaceActiveEntry(with: entry)
        }
    }

    private func appendOrUpdatePath(_ entry: StackEntry) {
        if let existingIndex = path.firstIndex(where: { $0.id == entry.id }) {
            let existing = path[existingIndex]
            if existing.id != entry.id || existing.url != entry.url || existing.title != entry.title || existing.entryIndex != entry.entryIndex {
                path[existingIndex] = entry
            }
            if existingIndex + 1 < path.count {
                path.removeSubrange((existingIndex + 1)...)
            }
            return
        }
        // Enforce strictly monotonic entryIndex along `path`.
        while let last = path.last, last.entryIndex >= entry.entryIndex {
            path.removeLast()
        }
        path.append(entry)
    }

    private func replaceActiveEntry(with entry: StackEntry) {
        if let cover = activeFullScreenCover {
            if cover.id != entry.id || cover.url != entry.url || cover.title != entry.title || cover.entryIndex != entry.entryIndex {
                activeFullScreenCover = entry
            }
        } else if let sheet = activeSheet {
            if sheet.id != entry.id || sheet.url != entry.url || sheet.title != entry.title || sheet.entryIndex != entry.entryIndex {
                activeSheet = entry
            }
        } else if let last = path.last {
            if last.id != entry.id || last.url != entry.url || last.title != entry.title || last.entryIndex != entry.entryIndex {
                path[path.count - 1] = entry
            }
        } else if let root = rootEntry {
            if root.id != entry.id || root.url != entry.url || root.title != entry.title || root.entryIndex != entry.entryIndex {
                rootEntry = entry
            }
        } else {
            rootEntry = entry
        }
    }

    private func storeSnapshot(_ snapshot: FyreNodeSnapshot, forKey key: String) {
        guard maxSnapshots > 0 else {
            evictAllSnapshots()
            return
        }

        snapshotsByKey[key] = snapshot
        snapshotOrder.removeAll { $0 == key }
        snapshotOrder.append(key)
        trimSnapshotsToLimit()
    }

    private func evictSnapshot(forKey key: String) {
        guard snapshotsByKey.removeValue(forKey: key) != nil else { return }
        snapshotOrder.removeAll { $0 == key }
        syncSnapshotCount()
    }

    private func evictUnreachableSnapshots(keeping retainedKeys: [String]) {
        let keepSet = Set(retainedKeys)
        let unreachableKeys = snapshotsByKey.keys.filter { !keepSet.contains($0) }
        guard !unreachableKeys.isEmpty else { return }
        for key in unreachableKeys {
            snapshotsByKey.removeValue(forKey: key)
        }
        snapshotOrder.removeAll { !keepSet.contains($0) }
        syncSnapshotCount()
    }

    private func trimSnapshotsToLimit() {
        let limit = max(0, maxSnapshots)
        while snapshotOrder.count > limit {
            let evictedKey = snapshotOrder.removeFirst()
            snapshotsByKey.removeValue(forKey: evictedKey)
        }
        syncSnapshotCount()
    }

    private func syncSnapshotCount() {
        let count = snapshotsByKey.count
        if snapshotCount != count {
            snapshotCount = count
        }
    }
}

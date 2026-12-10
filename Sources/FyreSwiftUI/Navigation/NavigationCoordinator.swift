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
    }

    /// Entries pushed onto `NavigationStack` after ``rootEntry``.
    public var path: [StackEntry] = [] {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            let popCount = oldValue.count - path.count
            guard popCount > 0 else { return }
            if let newTop = path.last {
                currentEntryIndex = newTop.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            } else {
                currentEntryIndex = max(0, currentEntryIndex - popCount)
            }
            onUserPop?(popCount)
        }
    }

    /// The root entry of the current navigation stack, if loaded.
    public private(set) var rootEntry: StackEntry?

    /// Currently presented modal sheet entry, if any.
    public var activeSheet: StackEntry? {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            guard oldValue != nil, activeSheet == nil else { return }
            if let top = path.last {
                currentEntryIndex = top.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            }
            onUserDismissSheet?()
        }
    }

    /// Currently presented full-screen cover entry, if any.
    public var activeFullScreenCover: StackEntry? {
        didSet {
            guard !isApplyingEngineNavigation, !isHandlingUserNavigation else { return }
            guard oldValue != nil, activeFullScreenCover == nil else { return }
            if let sheet = activeSheet {
                currentEntryIndex = sheet.entryIndex
            } else if let top = path.last {
                currentEntryIndex = top.entryIndex
            } else if let root = rootEntry {
                currentEntryIndex = root.entryIndex
            }
            onUserDismissFullScreenCover?()
        }
    }

    /// The current history entry index reported by the engine.
    public private(set) var currentEntryIndex: Int = 0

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

    /// Number of frozen snapshots currently retained.
    public var snapshotCount: Int {
        snapshotsByKey.count
    }

    @ObservationIgnored
    private var snapshotsByKey: [String: FyreNodeSnapshot] = [:]

    @ObservationIgnored
    private var snapshotOrder: [String] = []

    @ObservationIgnored
    private var isApplyingEngineNavigation: Bool = false

    @ObservationIgnored
    private var isHandlingUserNavigation: Bool = false

    public init(maxSnapshots: Int = 16) {
        self.maxSnapshots = maxSnapshots
    }

    /// The entry key currently active at the top of the visual hierarchy.
    private var activeEntryKey: String? {
        activeFullScreenCover?.id ?? activeSheet?.id ?? path.last?.id ?? rootEntry?.id
    }

    // MARK: - Engine-Driven Navigation

    /// Processes a navigation event emitted by the engine, capturing a frozen
    /// snapshot of the outgoing document tree before updating the stack.
    public func handleNavigationEvent(_ event: FyreNavigationEvent, currentRoot: FyreNode?) {
        handleNavigationEvent(event, outgoingSnapshot: currentRoot?.frozenSnapshot())
    }

    /// Processes a navigation event emitted by the engine using a pre-captured
    /// outgoing ``FyreNodeSnapshot`` (useful when `.resetDocument` commits arrive
    /// immediately before the corresponding navigation event).
    public func handleNavigationEvent(
        _ event: FyreNavigationEvent,
        outgoingSnapshot: FyreNodeSnapshot?
    ) {
        isApplyingEngineNavigation = true
        defer { isApplyingEngineNavigation = false }

        if let outgoingSnapshot, let outgoingKey = activeEntryKey, outgoingKey != event.entryKey {
            storeSnapshot(outgoingSnapshot, forKey: outgoingKey)
        }

        let entry = StackEntry(
            id: event.entryKey,
            entryIndex: event.entryIndex,
            url: event.url,
            title: event.title,
            presentationHint: event.presentationHint
        )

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

        currentEntryIndex = event.entryIndex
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

        goBackHandler(popCount)
    }

    /// Handles user dismissal of the currently presented sheet.
    public func handleSheetDismissed(goBackHandler: () -> Void) {
        guard !isApplyingEngineNavigation else { return }
        guard activeSheet != nil else { return }

        isHandlingUserNavigation = true
        activeSheet = nil
        isHandlingUserNavigation = false
        if let top = path.last {
            currentEntryIndex = top.entryIndex
        } else if let root = rootEntry {
            currentEntryIndex = root.entryIndex
        }

        goBackHandler()
    }

    /// Handles user dismissal of the currently presented full-screen cover.
    public func handleFullScreenCoverDismissed(goBackHandler: () -> Void) {
        guard !isApplyingEngineNavigation else { return }
        guard activeFullScreenCover != nil else { return }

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

        goBackHandler()
    }

    // MARK: - Snapshot Cache

    /// Retrieves a cached frozen snapshot for `entryKey`, if retained.
    public func snapshot(for entryKey: String) -> FyreNodeSnapshot? {
        snapshotsByKey[entryKey]
    }

    /// Evicts all retained snapshots (for example, in response to memory pressure).
    public func evictAllSnapshots() {
        snapshotsByKey.removeAll()
        snapshotOrder.removeAll()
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
        evictAllSnapshots()
    }

    // MARK: - Private Transition Helpers

    private func applyCommittedOrPush(entry: StackEntry, allowTraversal: Bool) {
        switch entry.presentationHint {
        case .sheet:
            if rootEntry == nil {
                rootEntry = entry
            } else {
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

        if allowTraversal && entry.entryIndex < currentEntryIndex {
            applyTraverse(entry: entry)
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
        path.append(entry)
    }

    private func applyReplace(entry: StackEntry) {
        switch entry.presentationHint {
        case .sheet:
            if rootEntry == nil {
                rootEntry = entry
            } else {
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
                rootEntry = entry
            } else if rootEntry == nil {
                rootEntry = entry
            } else {
                // Entry sits between root and previously popped entries.
                switch entry.presentationHint {
                case .sheet:
                    activeSheet = entry
                case .fullScreenCover:
                    activeFullScreenCover = entry
                default:
                    path.append(entry)
                }
            }
        } else if entry.entryIndex > currentEntryIndex {
            // Forward traversal (e.g. history.forward() or history.go(+N)).
            switch entry.presentationHint {
            case .sheet:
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
                if rootEntry == nil {
                    rootEntry = entry
                } else if path.last?.id != entry.id {
                    path.append(entry)
                } else {
                    path[path.count - 1] = entry
                }
            }
        } else {
            // Same index traversal: update metadata in place.
            replaceActiveEntry(with: entry)
        }
    }

    private func replaceActiveEntry(with entry: StackEntry) {
        if activeFullScreenCover != nil {
            activeFullScreenCover = entry
        } else if activeSheet != nil {
            activeSheet = entry
        } else if !path.isEmpty {
            path[path.count - 1] = entry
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

    private func trimSnapshotsToLimit() {
        let limit = max(0, maxSnapshots)
        while snapshotOrder.count > limit {
            let evictedKey = snapshotOrder.removeFirst()
            snapshotsByKey.removeValue(forKey: evictedKey)
        }
    }
}

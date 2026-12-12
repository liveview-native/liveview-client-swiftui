import Foundation

/// Unique identifier for a browser tab managed by a ``FyreEngineHost``.
public typealias FyreTabID = UInt64

/// Unique identifier for a DOM/VML node within a tab's document tree.
public typealias FyreNodeID = UInt64

/// The structural kind of a node in a ``FyreSubtreeNode`` tree.
public enum FyreNodeKind: UInt8, Sendable, Equatable, Hashable {
    case document
    case element
    case text
    case comment
    case documentType
    case documentFragment
    case template
}

/// Bitmask of interactive and pseudo-class states currently active on a node.
public struct FyreInteractionStates: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let hover = FyreInteractionStates(rawValue: 1 << 0)
    public static let active = FyreInteractionStates(rawValue: 1 << 1)
    public static let focus = FyreInteractionStates(rawValue: 1 << 2)
    public static let focusVisible = FyreInteractionStates(rawValue: 1 << 3)
    public static let disabled = FyreInteractionStates(rawValue: 1 << 4)
    public static let checked = FyreInteractionStates(rawValue: 1 << 5)
}

/// Typed live control state synchronized between the engine and native UI controls.
public enum FyreControlState: Sendable, Equatable {
    case none
    case text(value: String, selectionStart: Int? = nil, selectionEnd: Int? = nil)
    case checked(Bool)
    case selection(values: [String])
    case numeric(value: Double, min: Double? = nil, max: Double? = nil, step: Double? = nil)
    case date(iso8601: String)
    case multiDate(iso8601Values: [String])
    case color(cssValue: String)
}

/// Immutable snapshot of a node and its descendant subtree emitted in a ``RenderCommit``.
///
/// Children are stored inside a reference-counted box with an iterative `deinit` so
/// dropping deeply nested trees (depth 2,000+) on 512 KB cooperative pool threads
/// never triggers recursive destructor stack overflows (`SIGBUS`).
public struct FyreSubtreeNode: Sendable, Equatable {
    private final class ChildrenBox: @unchecked Sendable {
        var children: [FyreSubtreeNode]

        init(_ children: [FyreSubtreeNode]) {
            self.children = children
        }

        deinit {
            guard !children.isEmpty else { return }
            var stack: [ChildrenBox] = []
            var current = children
            children.removeAll(keepingCapacity: false)
            for child in current {
                if let box = child.childrenBox {
                    stack.append(box)
                }
            }
            current.removeAll(keepingCapacity: false)

            while var box = stack.popLast() {
                if isKnownUniquelyReferenced(&box) {
                    var nested = box.children
                    box.children.removeAll(keepingCapacity: false)
                    for child in nested {
                        if let childBox = child.childrenBox {
                            stack.append(childBox)
                        }
                    }
                    nested.removeAll(keepingCapacity: false)
                }
            }
        }
    }

    public let id: FyreNodeID
    public let kind: FyreNodeKind
    public let tagName: String
    public let textValue: String
    public let attributes: [String: String]
    public let controlState: FyreControlState
    public let interactionStates: FyreInteractionStates
    /// Pre-split, `var()`/`attr()`-resolved VSS modifier statements emitted by the engine
    /// (VSS 1.0 §12.1), or `nil` when styles were not pre-resolved by the engine.
    public let resolvedStyleStatements: [String]?
    private let childrenBox: ChildrenBox?

    public var children: [FyreSubtreeNode] {
        childrenBox?.children ?? []
    }

    public init(
        id: FyreNodeID,
        kind: FyreNodeKind,
        tagName: String = "",
        textValue: String = "",
        attributes: [String: String] = [:],
        controlState: FyreControlState = .none,
        interactionStates: FyreInteractionStates = [],
        resolvedStyleStatements: [String]? = nil,
        children: [FyreSubtreeNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.controlState = controlState
        self.interactionStates = interactionStates
        self.resolvedStyleStatements = resolvedStyleStatements
        self.childrenBox = children.isEmpty ? nil : ChildrenBox(children)
    }

    /// Iterative equality comparison that avoids call-stack recursion on deep trees.
    public static func == (lhs: FyreSubtreeNode, rhs: FyreSubtreeNode) -> Bool {
        var stack: [(FyreSubtreeNode, FyreSubtreeNode)] = [(lhs, rhs)]
        while let (a, b) = stack.popLast() {
            guard a.id == b.id,
                  a.kind == b.kind,
                  a.tagName == b.tagName,
                  a.textValue == b.textValue,
                  a.attributes == b.attributes,
                  a.controlState == b.controlState,
                  a.interactionStates == b.interactionStates,
                  a.resolvedStyleStatements == b.resolvedStyleStatements
            else {
                return false
            }
            if a.childrenBox === b.childrenBox {
                continue
            }
            guard let lhsBox = a.childrenBox, let rhsBox = b.childrenBox else {
                let lhsEmpty = a.childrenBox?.children.isEmpty ?? true
                let rhsEmpty = b.childrenBox?.children.isEmpty ?? true
                if lhsEmpty && rhsEmpty {
                    continue
                }
                return false
            }
            let lhsChildren = lhsBox.children
            let rhsChildren = rhsBox.children
            guard lhsChildren.count == rhsChildren.count else {
                return false
            }
            for index in lhsChildren.indices.reversed() {
                stack.append((lhsChildren[index], rhsChildren[index]))
            }
        }
        return true
    }
}

/// Target alignment anchor for programmatic `element.scrollIntoView(...)` commands.
public enum FyreScrollAnchor: String, Sendable, Equatable, Hashable {
    case top
    case center
    case bottom
    case leading
    case trailing
    case nearest
}

/// Atomic mutation operation applied to a tab's rendered document tree.
public enum RenderOp: Sendable, Equatable {
    case resetDocument(root: FyreSubtreeNode)
    case insertSubtree(parentID: FyreNodeID, previousSiblingID: FyreNodeID?, node: FyreSubtreeNode)
    case removeNode(nodeID: FyreNodeID)
    case setAttribute(nodeID: FyreNodeID, name: String, value: String)
    case removeAttribute(nodeID: FyreNodeID, name: String)
    case setText(nodeID: FyreNodeID, text: String)
    case setControlState(nodeID: FyreNodeID, state: FyreControlState)
    case setFocus(nodeID: FyreNodeID?)
    case setInteractionStates(nodeID: FyreNodeID, states: FyreInteractionStates)
    case scrollTo(nodeID: FyreNodeID, x: Double, y: Double, animated: Bool = false)
    case scrollIntoView(nodeID: FyreNodeID, anchor: FyreScrollAnchor = .center, animated: Bool = false)
    /// Sets pre-split, `var()`/`attr()`-resolved VSS modifier statements on `nodeID` (VSS 1.0 §12.1).
    case setResolvedStyles(nodeID: FyreNodeID, statements: [String]?)
    /// Sets resolved VSS modifier statements on `nodeID` by indexing into ``RenderCommit/styleTable``.
    case setInternedStyles(nodeID: FyreNodeID, indices: [Int])
}

/// Ordered, atomic batch of ``RenderOp`` mutations emitted for a tab.
public struct RenderCommit: Sendable, Equatable {
    public let tabID: FyreTabID
    public let sequence: UInt64
    public let timestampNanoseconds: UInt64
    public let ops: [RenderOp]
    /// Optional interned VSS modifier statement table referenced by ``RenderOp/setInternedStyles(nodeID:indices:)``.
    public let styleTable: [String]

    public init(
        tabID: FyreTabID,
        sequence: UInt64,
        timestampNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds,
        ops: [RenderOp],
        styleTable: [String] = []
    ) {
        self.tabID = tabID
        self.sequence = sequence
        self.timestampNanoseconds = timestampNanoseconds
        self.ops = ops
        self.styleTable = styleTable
    }
}

/// Native presentation transition hint attached to a navigation event.
public enum FyrePresentationHint: String, Sendable, Equatable, Hashable {
    case push
    case replace
    case sheet
    case fullScreenCover
    case popToRoot
}

/// Classification of a navigation lifecycle transition.
public enum FyreNavigationKind: String, Sendable, Equatable, Hashable {
    case committed
    case sameDocumentPush
    case sameDocumentReplace
    case sameDocumentTraverse
}

/// Navigation state update emitted by a ``FyreEngineHost``.
public struct FyreNavigationEvent: Sendable, Equatable {
    public let tabID: FyreTabID
    public let kind: FyreNavigationKind
    public let url: URL
    public let title: String?
    public let entryIndex: Int
    public let entryKey: String
    public let presentationHint: FyrePresentationHint?

    public init(
        tabID: FyreTabID,
        kind: FyreNavigationKind,
        url: URL,
        title: String? = nil,
        entryIndex: Int = 0,
        entryKey: String = "",
        presentationHint: FyrePresentationHint? = nil
    ) {
        self.tabID = tabID
        self.kind = kind
        self.url = url
        self.title = title
        self.entryIndex = entryIndex
        self.entryKey = entryKey
        self.presentationHint = presentationHint
    }
}

/// Kind of modal dialog requested by the engine.
public enum FyreDialogKind: Sendable, Equatable {
    case alert(message: String)
    case confirm(message: String)
    case prompt(message: String, defaultText: String)
}

/// Modal dialog request awaiting a ``FyreDialogResponse`` from the UI layer.
public struct FyreDialogRequest: Sendable, Identifiable, Equatable {
    public let id: UInt64
    public let tabID: FyreTabID
    public let kind: FyreDialogKind

    public init(id: UInt64, tabID: FyreTabID, kind: FyreDialogKind) {
        self.id = id
        self.tabID = tabID
        self.kind = kind
    }
}

/// User response to a ``FyreDialogRequest``.
public enum FyreDialogResponse: Sendable, Equatable {
    case accepted(text: String?)
    case dismissed
}

/// Severity level for console messages emitted by a ``FyreEngineHost``.
public enum FyreConsoleLevel: String, Sendable, Equatable {
    case debug
    case log
    case info
    case warning
    case error
}

/// Keyboard modifier flags for ``FyreInputEvent/key(nodeID:key:code:isDown:modifiers:)``.
public struct FyreKeyModifiers: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let shift = FyreKeyModifiers(rawValue: 1 << 0)
    public static let control = FyreKeyModifiers(rawValue: 1 << 1)
    public static let option = FyreKeyModifiers(rawValue: 1 << 2)
    public static let command = FyreKeyModifiers(rawValue: 1 << 3)
}

/// Composition lifecycle phase for IME text input events.
public enum FyreIMEPhase: String, Sendable, Equatable {
    case start
    case update
    case end
}

/// User interaction or mutation event dispatched from the UI layer to a ``FyreEngineHost``.
public enum FyreInputEvent: Sendable, Equatable {
    case activate(nodeID: FyreNodeID)
    case editControl(nodeID: FyreNodeID, state: FyreControlState)
    case key(nodeID: FyreNodeID?, key: String, code: String, isDown: Bool, modifiers: FyreKeyModifiers)
    case ime(nodeID: FyreNodeID, phase: FyreIMEPhase, text: String)
    case focus(nodeID: FyreNodeID?)
    case hover(nodeID: FyreNodeID, isHovering: Bool)
    case customEvent(nodeID: FyreNodeID, name: String, detailJSON: String?)
    case attributeMutation(nodeID: FyreNodeID, name: String, value: String?, eventName: String, detailJSON: String?)
}

/// Preferred appearance color scheme reported to the engine.
public enum FyreColorScheme: String, Sendable, Equatable {
    case light
    case dark
    case system
}

/// System and accessibility preferences synchronized with the engine.
public struct FyreUserPreferences: Sendable, Equatable {
    public var colorScheme: FyreColorScheme
    public var reducedMotion: Bool
    public var highContrast: Bool

    public init(
        colorScheme: FyreColorScheme = .system,
        reducedMotion: Bool = false,
        highContrast: Bool = false
    ) {
        self.colorScheme = colorScheme
        self.reducedMotion = reducedMotion
        self.highContrast = highContrast
    }
}

/// Viewport dimensions and display characteristics for a tab.
public struct FyreViewportMetrics: Sendable, Equatable {
    public var width: Double
    public var height: Double
    public var scaleFactor: Double
    public var refreshRateHz: Double

    public init(
        width: Double = 0,
        height: Double = 0,
        scaleFactor: Double = 1,
        refreshRateHz: Double = 60
    ) {
        self.width = width
        self.height = height
        self.scaleFactor = scaleFactor
        self.refreshRateHz = refreshRateHz
    }
}

/// CSS environment variables exposed to layout and stylesheets.
public struct FyreCSSEnv: Sendable, Equatable {
    public var safeAreaTop: Double
    public var safeAreaBottom: Double
    public var safeAreaLeading: Double
    public var safeAreaTrailing: Double
    public var keyboardInsetBottom: Double
    public var preferredTextScale: Double

    public init(
        safeAreaTop: Double = 0,
        safeAreaBottom: Double = 0,
        safeAreaLeading: Double = 0,
        safeAreaTrailing: Double = 0,
        keyboardInsetBottom: Double = 0,
        preferredTextScale: Double = 1.0
    ) {
        self.safeAreaTop = safeAreaTop
        self.safeAreaBottom = safeAreaBottom
        self.safeAreaLeading = safeAreaLeading
        self.safeAreaTrailing = safeAreaTrailing
        self.keyboardInsetBottom = keyboardInsetBottom
        self.preferredTextScale = preferredTextScale
    }
}

/// System memory pressure notification level.
public enum FyreMemoryPressureLevel: Sendable, Equatable {
    case warning
    case critical
}

/// Platform-independent 2D rectangle in logical viewport points.
public struct FyreRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let zero = FyreRect(x: 0, y: 0, width: 0, height: 0)

    public init(x: Double = 0, y: Double = 0, width: Double = 0, height: Double = 0) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Returns `true` when `(px, py)` lies within the half-open bounds `[x, x + width) × [y, y + height)`.
    public func contains(x px: Double, y py: Double) -> Bool {
        guard x.isFinite, y.isFinite, width.isFinite, height.isFinite,
              px.isFinite, py.isFinite,
              width > 0, height > 0 else {
            return false
        }
        return px >= x && (px - x) < width && py >= y && (py - y) < height
    }
}

/// Scroll offset and content/viewport extents for a scrollable node.
public struct FyreScrollMetrics: Sendable, Equatable {
    public var offsetX: Double
    public var offsetY: Double
    public var contentWidth: Double
    public var contentHeight: Double
    public var viewportWidth: Double
    public var viewportHeight: Double

    public init(
        offsetX: Double = 0,
        offsetY: Double = 0,
        contentWidth: Double = 0,
        contentHeight: Double = 0,
        viewportWidth: Double = 0,
        viewportHeight: Double = 0
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
        self.viewportWidth = viewportWidth
        self.viewportHeight = viewportHeight
    }
}

// MARK: - Remote & CSS @font-face Types

/// CSS Fonts Level 4 numeric font weight (`100`–`900`).
public enum FyreFontWeight: Int, Sendable, Equatable, Hashable, Comparable, CaseIterable {
    case ultraLight = 100
    case thin = 200
    case light = 300
    case regular = 400
    case medium = 500
    case semibold = 600
    case bold = 700
    case heavy = 800
    case black = 900

    public static func < (lhs: FyreFontWeight, rhs: FyreFontWeight) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Parses CSS numeric (`"100"`–`"900"`) or keyword (`"normal"`, `"bold"`, `"semibold"`, etc.) weights.
    public init?(cssValue: String) {
        let token = cssValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let numeric = Int(token) {
            let clamped = min(max(numeric, 100), 900)
            let snapped = ((clamped + 50) / 100) * 100
            self.init(rawValue: min(max(snapped, 100), 900))
            return
        }
        switch token {
        case "ultralight", "ultra-light", "extralight", "extra-light":
            self = .ultraLight
        case "thin":
            self = .thin
        case "light":
            self = .light
        case "normal", "regular", "book":
            self = .regular
        case "medium":
            self = .medium
        case "semibold", "semi-bold", "demibold", "demi-bold":
            self = .semibold
        case "bold":
            self = .bold
        case "heavy", "extrabold", "extra-bold":
            self = .heavy
        case "black", "ultrabold", "ultra-bold":
            self = .black
        default:
            return nil
        }
    }
}

/// CSS `font-style` classification for `@font-face` matching.
public enum FyreFontStyle: String, Sendable, Equatable, Hashable, CaseIterable {
    case normal
    case italic
    case oblique

    public var isSlanted: Bool {
        self == .italic || self == .oblique
    }

    public init?(cssValue: String) {
        let token = cssValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch token {
        case "normal", "upright":
            self = .normal
        case "italic":
            self = .italic
        case "oblique":
            self = .oblique
        default:
            return nil
        }
    }
}

/// CSS `font-display` loading behavior for remote web fonts.
public enum FyreFontDisplay: String, Sendable, Equatable, Hashable, CaseIterable {
    case auto
    case block
    case swap
    case fallback
    case optional

    public init?(cssValue: String) {
        self.init(rawValue: cssValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}

/// Declarative CSS `@font-face` descriptor pairing an author-chosen CSS family alias
/// with its weight, style, `font-display` policy, and optional remote source URL.
public struct FyreFontFaceDescriptor: Sendable, Equatable, Hashable {
    public let family: String
    public let sourceURL: URL?
    public let weight: FyreFontWeight
    public let style: FyreFontStyle
    public let display: FyreFontDisplay

    public init(
        family: String,
        sourceURL: URL? = nil,
        weight: FyreFontWeight = .regular,
        style: FyreFontStyle = .normal,
        display: FyreFontDisplay = .swap
    ) {
        self.family = family
        self.sourceURL = sourceURL
        self.weight = weight
        self.style = style
        self.display = display
    }
}

/// Font face declaration emitted by Crane (or a mock host) to the native renderer.
///
/// When ``data`` is provided (e.g. pre-fetched and WOFF/WOFF2-decompressed SFNT bytes from Crane),
/// the renderer registers those bytes immediately; when ``data`` is `nil`, the renderer fetches
/// ``descriptor/sourceURL`` via its configured ``FyreFontResourceFetcher``.
public struct FyreFontFacePayload: Sendable, Equatable {
    public let descriptor: FyreFontFaceDescriptor
    public let data: Data?
    public let fileExtension: String?

    public init(
        descriptor: FyreFontFaceDescriptor,
        data: Data? = nil,
        fileExtension: String? = nil
    ) {
        self.descriptor = descriptor
        self.data = data
        self.fileExtension = fileExtension
    }
}

// MARK: - VML §3.3 Head Lifecycle Templates & PWA Connection State

/// Lifecycle template relation (`<head><template rel="...">`) defined by VML §3.3.
public enum FyreLifecycleTemplateKind: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    case launch
    case connecting
    case disconnected
    case error
}

/// Presentation behavior for `<head>` lifecycle templates when rendered over a tab session.
public enum FyreLifecyclePresentation: String, Sendable, Equatable, Hashable, CaseIterable, Codable {
    /// Cold start full-screen; when `body` already exists, floats as a non-blocking overlay.
    case automatic
    /// Explicitly floats over an already-rendered `body`; full-screen on cold start.
    case overlay
    /// Full-screen takeover even when `body` exists, keeping `FyreNodeStore` alive underneath.
    case replace
}

/// Structured navigation failure metadata reported by a ``FyreEngineHost``.
public struct FyreNavigationFailure: Sendable, Equatable, Hashable {
    public let url: URL
    public let message: String
    public let statusCode: Int?
    public let isOffline: Bool

    public init(
        url: URL,
        message: String,
        statusCode: Int? = nil,
        isOffline: Bool = false
    ) {
        self.url = url
        self.message = message
        self.statusCode = statusCode
        self.isOffline = isOffline
    }
}

/// Live connection and loading lifecycle state for a tab session.
public enum FyreConnectionState: Sendable, Equatable, Hashable {
    case launch
    case connecting
    case connected
    case disconnected(reason: String? = nil)
    case error(FyreNavigationFailure)

    /// Corresponding VML §3.3 `<head>` lifecycle template relation, or `nil` when connected.
    public var lifecycleTemplateKind: FyreLifecycleTemplateKind? {
        switch self {
        case .launch:
            return .launch
        case .connecting:
            return .connecting
        case .connected:
            return nil
        case .disconnected:
            return .disconnected
        case .error:
            return .error
        }
    }
}

/// Live device network reachability snapshot forwarded to a ``FyreEngineHost``
/// (used by Crane to drive `navigator.onLine` and `window` `online`/`offline` events).
public struct FyreReachabilityState: Sendable, Equatable, Hashable {
    public let isConnected: Bool
    public let isExpensive: Bool
    public let isConstrained: Bool
    public let interfaceKind: String

    public init(
        isConnected: Bool,
        isExpensive: Bool = false,
        isConstrained: Bool = false,
        interfaceKind: String = "other"
    ) {
        self.isConnected = isConnected
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.interfaceKind = interfaceKind
    }
}

// MARK: - VSS 1.0 Dialect Capabilities (§9.3)

/// Dialect capability manifest published by a native UI renderer to the VSS engine
/// (e.g., Crane) at session initialization for O(1) local `@supports (...)` evaluation
/// plus optional memoized signature-level probes (VSS 1.0 §9.3).
public struct FyreDialectCapabilities: Sendable {
    /// Active UI dialect identifier (e.g., `"swiftui"`, `"compose"`).
    public let dialect: String
    /// Exact case-sensitive set of natively supported element tag names.
    public let supportedElements: Set<String>
    /// Exact case-sensitive set of natively supported modifier names.
    public let supportedModifiers: Set<String>
    /// Optional signature-level capability probe invoked when `@supports (<modifier-call>)`
    /// includes arguments (e.g., `tabViewStyle(.sidebarAdaptable)`). Engines MUST memoize results.
    public let supportsModifierSignature: (@Sendable (String) -> Bool)?

    public init(
        dialect: String = "swiftui",
        supportedElements: Set<String> = [],
        supportedModifiers: Set<String> = [],
        supportsModifierSignature: (@Sendable (String) -> Bool)? = nil
    ) {
        self.dialect = dialect
        self.supportedElements = supportedElements
        self.supportedModifiers = supportedModifiers
        self.supportsModifierSignature = supportsModifierSignature
    }
}

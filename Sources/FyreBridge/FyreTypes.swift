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
        children: [FyreSubtreeNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.tagName = tagName
        self.textValue = textValue
        self.attributes = attributes
        self.controlState = controlState
        self.interactionStates = interactionStates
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
                  a.interactionStates == b.interactionStates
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
}

/// Ordered, atomic batch of ``RenderOp`` mutations emitted for a tab.
public struct RenderCommit: Sendable, Equatable {
    public let tabID: FyreTabID
    public let sequence: UInt64
    public let timestampNanoseconds: UInt64
    public let ops: [RenderOp]

    public init(
        tabID: FyreTabID,
        sequence: UInt64,
        timestampNanoseconds: UInt64 = DispatchTime.now().uptimeNanoseconds,
        ops: [RenderOp]
    ) {
        self.tabID = tabID
        self.sequence = sequence
        self.timestampNanoseconds = timestampNanoseconds
        self.ops = ops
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

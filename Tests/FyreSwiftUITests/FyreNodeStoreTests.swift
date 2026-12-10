import Foundation
import Observation
import Synchronization
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

private final class ObservationFlag: Sendable {
    private let flag = Mutex<Bool>(false)

    var value: Bool {
        flag.withLock { $0 }
    }

    func mark() {
        flag.withLock { $0 = true }
    }
}

private struct StrictIntParseStrategy: ParseStrategy {
    struct ParseError: Error {}

    func parse(_ value: String) throws -> Int {
        guard let parsed = Int(value) else {
            throw ParseError()
        }
        return parsed
    }
}

@Suite("FyreNodeStore & FyreNode Tests")
@MainActor
struct FyreNodeStoreTests {
    // MARK: - Helpers

    private func makeBasicTree() -> FyreSubtreeNode {
        FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    attributes: ["spacing": "8"],
                    children: [
                        FyreSubtreeNode(
                            id: 3,
                            kind: .element,
                            tagName: "Text",
                            attributes: ["id": "first"],
                            children: [
                                FyreSubtreeNode(id: 4, kind: .text, textValue: "First"),
                            ]
                        ),
                        FyreSubtreeNode(
                            id: 5,
                            kind: .element,
                            tagName: "Text",
                            attributes: ["id": "second"],
                            children: [
                                FyreSubtreeNode(id: 6, kind: .text, textValue: "Second"),
                            ]
                        ),
                    ]
                ),
            ]
        )
    }

    // MARK: - Document Reset & Indexing

    @Test("Initial resetDocument populates root, nodesByID index, nodeCount, and parent back-links")
    func resetDocumentPopulatesRootIndexAndParentLinks() throws {
        let store = FyreNodeStore()
        #expect(store.root == nil)
        #expect(store.nodeCount == 0)
        #expect(store.lastSequence == 0)

        let result = store.apply(
            RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
        )
        #expect(result == .applied)
        #expect(store.lastSequence == 1)
        #expect(store.nodeCount == 6)

        let root = try #require(store.root)
        #expect(root.id == 1)
        #expect(root.kind == .document)
        #expect(root.parent == nil)

        let vstack = try #require(store.node(for: 2))
        #expect(vstack.tagName == "VStack")
        #expect(vstack.parent === root)

        let firstTextEl = try #require(store.node(for: 3))
        let firstTextLeaf = try #require(store.node(for: 4))
        let secondTextEl = try #require(store.node(for: 5))
        let secondTextLeaf = try #require(store.node(for: 6))

        #expect(firstTextEl.parent === vstack)
        #expect(firstTextLeaf.parent === firstTextEl)
        #expect(secondTextEl.parent === vstack)
        #expect(secondTextLeaf.parent === secondTextEl)
        #expect(vstack.children.map(\.id) == [3, 5])
    }

    @Test("Subsequent resetDocument evicts previous nodes, clears geometry, and clears focusedNodeID")
    func resetDocumentReplacesTreeAndClearsGeometryAndFocus() throws {
        let geometry = GeometrySnapshot()
        let store = FyreNodeStore(geometry: geometry)

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 1,
                    ops: [
                        .resetDocument(root: makeBasicTree()),
                        .setFocus(nodeID: 3),
                    ]
                )
            ) == .applied
        )
        geometry.updateNode(3, frame: FyreRect(x: 0, y: 0, width: 100, height: 24), isRendered: true)
        #expect(store.focusedNodeID == 3)
        #expect(geometry.trackedNodeCount == 1)

        let replacement = FyreSubtreeNode(
            id: 100,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 101, kind: .element, tagName: "Text"),
            ]
        )
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.resetDocument(root: replacement)])
            ) == .applied
        )

        #expect(store.nodeCount == 2)
        #expect(store.root?.id == 100)
        #expect(store.node(for: 1) == nil)
        #expect(store.node(for: 3) == nil)
        #expect(store.node(for: 101)?.tagName == "Text")
        #expect(store.focusedNodeID == nil)
        #expect(geometry.trackedNodeCount == 0)
    }

    // MARK: - Subtree Insertion

    @Test("insertSubtree with nil previousSiblingID prepends at index 0 (prior client bug regression)")
    func insertSubtreeWithNilPreviousSiblingPrependsAtIndexZero() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let prepended = FyreSubtreeNode(
            id: 20,
            kind: .element,
            tagName: "Text",
            children: [FyreSubtreeNode(id: 21, kind: .text, textValue: "Zero")]
        )
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: nil, node: prepended)]
                )
            ) == .applied
        )

        let vstack = try #require(store.node(for: 2))
        #expect(vstack.children.map(\.id) == [20, 3, 5])
        #expect(store.node(for: 20)?.parent === vstack)
        #expect(store.node(for: 21)?.parent === store.node(for: 20))
        #expect(store.nodeCount == 8)

        // Prepending again puts the newest node at index 0 ahead of node 20.
        let prependedAgain = FyreSubtreeNode(id: 22, kind: .element, tagName: "Spacer")
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: nil, node: prependedAgain)]
                )
            ) == .applied
        )
        #expect(vstack.children.map(\.id) == [22, 20, 3, 5])
    }

    @Test("insertSubtree after a specific sibling inserts at siblingIndex + 1")
    func insertSubtreeAfterSpecificSibling() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let middleNode = FyreSubtreeNode(id: 30, kind: .element, tagName: "Divider")
        let trailingNode = FyreSubtreeNode(id: 31, kind: .element, tagName: "Button")
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [
                        .insertSubtree(parentID: 2, previousSiblingID: 3, node: middleNode),
                        .insertSubtree(parentID: 2, previousSiblingID: 5, node: trailingNode),
                    ]
                )
            ) == .applied
        )

        let vstack = try #require(store.node(for: 2))
        #expect(vstack.children.map(\.id) == [3, 30, 5, 31])
        #expect(store.node(for: 30)?.parent === vstack)
        #expect(store.node(for: 31)?.parent === vstack)
    }

    @Test("insertSubtree falls back to appending when previousSiblingID is unknown")
    func insertSubtreeAppendFallbackWhenSiblingUnknown() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let appended = FyreSubtreeNode(id: 40, kind: .element, tagName: "Text")
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: 9999, node: appended)]
                )
            ) == .applied
        )

        let vstack = try #require(store.node(for: 2))
        #expect(vstack.children.map(\.id) == [3, 5, 40])
        #expect(store.node(for: 40)?.parent === vstack)
    }

    @Test("insertSubtree registers every nested descendant and wires parent back-links")
    func insertSubtreeNestedRegistersAllDescendantsAndParentLinks() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let nested = FyreSubtreeNode(
            id: 50,
            kind: .element,
            tagName: "HStack",
            children: [
                FyreSubtreeNode(
                    id: 51,
                    kind: .element,
                    tagName: "VStack",
                    children: [
                        FyreSubtreeNode(
                            id: 52,
                            kind: .element,
                            tagName: "Text",
                            children: [
                                FyreSubtreeNode(id: 53, kind: .text, textValue: "Deep leaf"),
                            ]
                        ),
                    ]
                ),
            ]
        )

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: 5, node: nested)]
                )
            ) == .applied
        )

        #expect(store.nodeCount == 10)
        let n50 = try #require(store.node(for: 50))
        let n51 = try #require(store.node(for: 51))
        let n52 = try #require(store.node(for: 52))
        let n53 = try #require(store.node(for: 53))

        #expect(n50.parent === store.node(for: 2))
        #expect(n51.parent === n50)
        #expect(n52.parent === n51)
        #expect(n53.parent === n52)
        #expect(n50.textContent == "Deep leaf")
    }

    @Test("insertSubtree ignores unknown parentID without mutating index")
    func insertSubtreeIgnoresUnknownParent() {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let orphan = FyreSubtreeNode(id: 60, kind: .element, tagName: "Text")
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 8888, previousSiblingID: nil, node: orphan)]
                )
            ) == .applied
        )

        #expect(store.nodeCount == 6)
        #expect(store.node(for: 60) == nil)
    }

    @Test("insertSubtree with existing node ID evicts stale subtree and prevents duplicate children")
    func insertSubtreeWithExistingIDEvictsStaleSubtreeBeforeReinserting() throws {
        let geometry = GeometrySnapshot()
        let store = FyreNodeStore(geometry: geometry)
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )
        geometry.updateNode(4, frame: FyreRect(x: 0, y: 0, width: 40, height: 20), isRendered: true)

        let replacement = FyreSubtreeNode(
            id: 3,
            kind: .element,
            tagName: "Text",
            attributes: ["id": "replaced"],
            children: [FyreSubtreeNode(id: 70, kind: .text, textValue: "Replaced")]
        )
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: 5, node: replacement)]
                )
            ) == .applied
        )

        let vstack = try #require(store.node(for: 2))
        #expect(vstack.children.map(\.id) == [5, 3])
        #expect(store.node(for: 4) == nil)
        #expect(geometry.layoutBox(for: 4) == nil)
        #expect(store.node(for: 70)?.textValue == "Replaced")
        #expect(store.nodeCount == 6)
    }

    // MARK: - Subtree Removal & Memory Leak Regression

    @Test("removeNode detaches child and recursively evicts node, all descendants, and geometry")
    func removeNodeDetachesAndEvictsDescendantsAndGeometry() throws {
        let geometry = GeometrySnapshot()
        let store = FyreNodeStore(geometry: geometry)

        let deepTree = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 2,
                    kind: .element,
                    tagName: "VStack",
                    children: [
                        FyreSubtreeNode(
                            id: 10,
                            kind: .element,
                            tagName: "HStack",
                            children: [
                                FyreSubtreeNode(
                                    id: 11,
                                    kind: .element,
                                    tagName: "Button",
                                    children: [
                                        FyreSubtreeNode(id: 12, kind: .text, textValue: "Click"),
                                    ]
                                ),
                                FyreSubtreeNode(id: 13, kind: .element, tagName: "Spacer"),
                            ]
                        ),
                        FyreSubtreeNode(id: 20, kind: .element, tagName: "Text"),
                    ]
                ),
            ]
        )

        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: deepTree)])
            ) == .applied
        )
        #expect(store.nodeCount == 7)

        for id: FyreNodeID in [2, 10, 11, 12, 13, 20] {
            geometry.updateNode(id, frame: FyreRect(x: 0, y: 0, width: 50, height: 20), isRendered: true)
            geometry.updateScroll(id, metrics: FyreScrollMetrics(offsetY: Double(id)))
        }
        #expect(geometry.trackedNodeCount == 6)

        let removedBranch = try #require(store.node(for: 10))
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.removeNode(nodeID: 10)])
            ) == .applied
        )

        #expect(removedBranch.parent == nil)
        #expect(store.node(for: 2)?.children.map(\.id) == [20])
        #expect(store.nodeCount == 3)

        // All evicted nodes must be absent from both nodesByID and GeometrySnapshot.
        for evictedID: FyreNodeID in [10, 11, 12, 13] {
            #expect(store.node(for: evictedID) == nil)
            #expect(geometry.layoutBox(for: evictedID) == nil)
            #expect(geometry.scrollPosition(for: evictedID) == nil)
        }

        // Surviving nodes remain intact in both store and geometry.
        #expect(store.node(for: 20) != nil)
        #expect(geometry.layoutBox(for: 20) != nil)
        #expect(geometry.trackedNodeCount == 2)
    }

    @Test("removeNode clears focusedNodeID when focused node or ancestor is removed, keeps unrelated focus")
    func removeNodeClearsFocusedNodeIDWhenFocusedDescendantRemoved() {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 1,
                    ops: [
                        .resetDocument(root: makeBasicTree()),
                        .setFocus(nodeID: 4),
                    ]
                )
            ) == .applied
        )
        #expect(store.focusedNodeID == 4)

        // Removing an unrelated branch (node 5) must preserve focus on node 4.
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.removeNode(nodeID: 5)])
            ) == .applied
        )
        #expect(store.focusedNodeID == 4)

        // Removing ancestor node 3 of focused descendant 4 must clear focusedNodeID.
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 3, ops: [.removeNode(nodeID: 3)])
            ) == .applied
        )
        #expect(store.focusedNodeID == nil)
    }

    @Test("removeNode on root clears root, index, focus, and geometry")
    func removeRootNodeClearsRootAndAllDescendants() {
        let geometry = GeometrySnapshot()
        let store = FyreNodeStore(geometry: geometry)
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 1,
                    ops: [
                        .resetDocument(root: makeBasicTree()),
                        .setFocus(nodeID: 6),
                    ]
                )
            ) == .applied
        )
        geometry.updateNode(6, frame: FyreRect(x: 0, y: 0, width: 20, height: 20), isRendered: true)

        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.removeNode(nodeID: 1)])
            ) == .applied
        )

        #expect(store.root == nil)
        #expect(store.nodeCount == 0)
        #expect(store.focusedNodeID == nil)
        #expect(geometry.trackedNodeCount == 0)
    }

    // MARK: - Attribute, Text, ControlState, Focus, and InteractionState Ops

    @Test("setAttribute and removeAttribute preserve exact case sensitivity")
    func setAndRemoveAttributeAreCaseSensitive() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [
                        .setAttribute(nodeID: 3, name: "isOn", value: "true"),
                        .setAttribute(nodeID: 3, name: "ison", value: "false"),
                        .setAttribute(nodeID: 3, name: "style", value: "font(.headline)"),
                    ]
                )
            ) == .applied
        )

        let node = try #require(store.node(for: 3))
        #expect(node.attributeValue(for: "isOn") == "true")
        #expect(node.attributeValue(for: "ison") == "false")
        #expect(node.style == "font(.headline)")

        // Removing lowercase "ison" must not remove camelCase "isOn".
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [.removeAttribute(nodeID: 3, name: "ison")]
                )
            ) == .applied
        )

        #expect(node.attributeValue(for: "isOn") == "true")
        #expect(node.attributeValue(for: "ison") == nil)
    }

    @Test("setText, setControlState, setFocus, and setInteractionStates update target nodes")
    func setTextControlStateFocusAndInteractionStates() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let textState = FyreControlState.text(value: "Updated", selectionStart: 2, selectionEnd: 7)
        let states: FyreInteractionStates = [.hover, .focus, .focusVisible]

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [
                        .setText(nodeID: 4, text: "Renamed"),
                        .setControlState(nodeID: 3, state: textState),
                        .setFocus(nodeID: 3),
                        .setInteractionStates(nodeID: 3, states: states),
                    ]
                )
            ) == .applied
        )

        #expect(try #require(store.node(for: 4)).textValue == "Renamed")
        let node3 = try #require(store.node(for: 3))
        #expect(node3.controlState == textState)
        #expect(node3.interactionStates == states)
        #expect(store.focusedNodeID == 3)

        // Clearing focus and switching control state works cleanly.
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [
                        .setControlState(nodeID: 3, state: .numeric(value: 42, min: 0, max: 100, step: 1)),
                        .setFocus(nodeID: nil),
                        .setInteractionStates(nodeID: 3, states: [.disabled]),
                    ]
                )
            ) == .applied
        )

        #expect(node3.controlState == .numeric(value: 42, min: 0, max: 100, step: 1))
        #expect(store.focusedNodeID == nil)
        #expect(node3.interactionStates == [.disabled])
    }

    @Test("Mutation operations targeting missing node IDs are safe no-ops")
    func mutationOpsOnMissingNodeIDsAreSafeNoOps() {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        let result = store.apply(
            RenderCommit(
                tabID: 1,
                sequence: 2,
                ops: [
                    .removeNode(nodeID: 777),
                    .setAttribute(nodeID: 777, name: "title", value: "Ghost"),
                    .removeAttribute(nodeID: 777, name: "title"),
                    .setText(nodeID: 777, text: "Ghost"),
                    .setControlState(nodeID: 777, state: .checked(true)),
                    .setInteractionStates(nodeID: 777, states: [.active]),
                ]
            )
        )
        #expect(result == .applied)
        #expect(store.nodeCount == 6)
        #expect(store.lastSequence == 2)
    }

    // MARK: - Sequence Continuity & Recovery

    @Test("Sequence gap returns .sequenceGap(expected:received:) without mutating store state")
    func sequenceGapReturnsGapWithoutMutatingState() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        // Forward gap: expected 2, received 5.
        let forwardGap = store.apply(
            RenderCommit(
                tabID: 1,
                sequence: 5,
                ops: [
                    .setText(nodeID: 4, text: "ShouldNotApply"),
                    .setAttribute(nodeID: 3, name: "corrupted", value: "true"),
                ]
            )
        )
        #expect(forwardGap == .sequenceGap(expected: 2, received: 5))
        #expect(store.lastSequence == 1)
        #expect(try #require(store.node(for: 4)).textValue == "First")
        #expect(try #require(store.node(for: 3)).attributeValue(for: "corrupted") == nil)

        // Duplicate / stale sequence: expected 2, received 1.
        let duplicateGap = store.apply(
            RenderCommit(
                tabID: 1,
                sequence: 1,
                ops: [.removeNode(nodeID: 3)]
            )
        )
        #expect(duplicateGap == .sequenceGap(expected: 2, received: 1))
        #expect(store.lastSequence == 1)
        #expect(store.node(for: 3) != nil)
    }

    @Test("Subsequent resetDocument recovers cleanly from a sequence gap and adopts new sequence")
    func resetDocumentRecoversFromSequenceGap() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 4, ops: [.setText(nodeID: 4, text: "Dropped")])
            ) == .sequenceGap(expected: 2, received: 4)
        )

        let resyncedRoot = FyreSubtreeNode(
            id: 200,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 201, kind: .element, tagName: "Text", children: [
                    FyreSubtreeNode(id: 202, kind: .text, textValue: "Recovered"),
                ]),
            ]
        )
        let recovery = store.apply(
            RenderCommit(tabID: 1, sequence: 10, ops: [.resetDocument(root: resyncedRoot)])
        )
        #expect(recovery == .applied)
        #expect(store.lastSequence == 10)
        #expect(store.nodeCount == 3)
        #expect(try #require(store.node(for: 202)).textValue == "Recovered")

        // Next contiguous sequence (11) applies normally.
        let next = store.apply(
            RenderCommit(tabID: 1, sequence: 11, ops: [.setText(nodeID: 202, text: "Live")])
        )
        #expect(next == .applied)
        #expect(store.lastSequence == 11)
        #expect(try #require(store.node(for: 202)).textValue == "Live")
    }

    @Test("store.reset() clears root, index, focus, sequence, and geometry")
    func storeResetClearsAllStateAndGeometry() {
        let geometry = GeometrySnapshot()
        let store = FyreNodeStore(geometry: geometry)
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 1,
                    ops: [
                        .resetDocument(root: makeBasicTree()),
                        .setFocus(nodeID: 3),
                    ]
                )
            ) == .applied
        )
        geometry.updateNode(3, frame: FyreRect(x: 0, y: 0, width: 10, height: 10), isRendered: true)

        store.reset()

        #expect(store.root == nil)
        #expect(store.nodeCount == 0)
        #expect(store.focusedNodeID == nil)
        #expect(store.lastSequence == 0)
        #expect(geometry.trackedNodeCount == 0)
    }

    // MARK: - FyreNode Helpers & Snapshotting

    @Test("FyreNode style, exact case-sensitive attributeValue, and ParseStrategy parsing")
    func nodeAttributeHelpersStyleAndCaseSensitivity() {
        let node = FyreNode(
            id: 1,
            kind: .element,
            tagName: "Toggle",
            attributes: [
                "style": "padding(12).tint(.blue)",
                "isOn": "true",
                "spacing": "16",
                "invalidInt": "not-a-number",
            ]
        )

        #expect(node.style == "padding(12).tint(.blue)")
        #expect(node.attributeValue(for: "isOn") == "true")
        #expect(node.attributeValue(for: "ison") == nil)
        #expect(node.attributeValue(for: "ISON") == nil)

        let parsedSpacing = node.attributeValue(for: "spacing", strategy: StrictIntParseStrategy())
        #expect(parsedSpacing == 16)
        #expect(node.attributeValue(for: "invalidInt", strategy: StrictIntParseStrategy()) == nil)
        #expect(node.attributeValue(for: "missing", strategy: StrictIntParseStrategy()) == nil)
    }

    @Test("FyreNode boolAttribute follows HTML boolean semantics with exact case sensitivity")
    func nodeBoolAttributeSemantics() {
        let node = FyreNode(
            id: 1,
            kind: .element,
            tagName: "Toggle",
            attributes: [
                "isOn": "true",
                "emptyPresent": "",
                "customValue": "yes",
                "explicitFalse": "false",
            ]
        )

        #expect(node.boolAttribute("isOn") == true)
        #expect(node.boolAttribute("ison") == false)
        #expect(node.boolAttribute("emptyPresent") == true)
        #expect(node.boolAttribute("customValue") == true)
        #expect(node.boolAttribute("explicitFalse") == false)
        #expect(node.boolAttribute("absent") == false)
    }

    @Test("FyreNode textContent, nonTemplateChildren, childNodes(in:default:), and hasTemplate")
    func nodeTextContentAndTemplateChildHelpers() {
        let header = FyreNode(id: 2, kind: .element, tagName: "Text", attributes: ["template": "header"], children: [
            FyreNode(id: 3, kind: .text, textValue: "Header "),
        ])
        let body = FyreNode(id: 4, kind: .element, tagName: "Text", children: [
            FyreNode(id: 5, kind: .text, textValue: "Body "),
        ])
        let footer = FyreNode(id: 6, kind: .element, tagName: "Text", attributes: ["template": "footer"], children: [
            FyreNode(id: 7, kind: .text, textValue: "Footer"),
        ])
        let container = FyreNode(id: 1, kind: .element, tagName: "Section", children: [header, body, footer])

        #expect(container.textContent == "Header Body Footer")
        #expect(body.children[0].textContent == "Body ")

        #expect(container.nonTemplateChildren().map(\.id) == [4])
        #expect(container.childNodes(in: "header").map(\.id) == [2])
        #expect(container.childNodes(in: "header", default: true).map(\.id) == [2, 4])
        #expect(container.childNodes(in: "missing").isEmpty)
        #expect(container.childNodes(in: "missing", default: true).map(\.id) == [4])

        #expect(container.hasTemplate("header") == true)
        #expect(container.hasTemplate("footer") == true)
        #expect(container.hasTemplate("HEADER") == false)
        #expect(container.hasTemplate("missing") == false)
        #expect(container.hasTemplate("missing", default: true) == true)
    }

    @Test("FyreNode frozenSnapshot() and toFyreNode() round-trip preserves full state and isolates mutations")
    func frozenSnapshotAndToFyreNodeRoundTrip() throws {
        let leaf = FyreNode(id: 3, kind: .text, textValue: "Original")
        let toggle = FyreNode(
            id: 2,
            kind: .element,
            tagName: "Toggle",
            attributes: ["isOn": "true", "style": "tint(.green)"],
            controlState: .checked(true),
            interactionStates: [.checked, .focus],
            children: [leaf]
        )
        let root = FyreNode(id: 1, kind: .document, children: [toggle])

        let snapshot = root.frozenSnapshot()

        // Mutate the live nodes after snapshotting.
        leaf.textValue = "Mutated"
        toggle.attributes["isOn"] = "false"
        toggle.controlState = .checked(false)
        toggle.interactionStates = [.disabled]

        let reconstructed = snapshot.toFyreNode()
        #expect(reconstructed !== root)
        #expect(reconstructed.id == 1)
        #expect(reconstructed.parent == nil)
        #expect(reconstructed.children.count == 1)

        let restoredToggle = try #require(reconstructed.children.first)
        #expect(restoredToggle !== toggle)
        #expect(restoredToggle.parent === reconstructed)
        #expect(restoredToggle.tagName == "Toggle")
        #expect(restoredToggle.attributes["isOn"] == "true")
        #expect(restoredToggle.style == "tint(.green)")
        #expect(restoredToggle.controlState == .checked(true))
        #expect(restoredToggle.interactionStates == [.checked, .focus])

        let restoredLeaf = try #require(restoredToggle.children.first)
        #expect(restoredLeaf.parent === restoredToggle)
        #expect(restoredLeaf.textValue == "Original")
        #expect(reconstructed.frozenSnapshot() == snapshot)
    }

    // MARK: - Performance Regression

    @Test("200-op RenderCommit burst applies well under 4 ms")
    func burst200OpRenderCommitPerformance() throws {
        let store = FyreNodeStore()

        var rowChildren: [FyreSubtreeNode] = []
        rowChildren.reserveCapacity(100)
        for index in 0..<100 {
            let rowID = FyreNodeID(1000 + index * 2)
            let textID = FyreNodeID(1000 + index * 2 + 1)
            rowChildren.append(
                FyreSubtreeNode(
                    id: rowID,
                    kind: .element,
                    tagName: "Text",
                    attributes: ["id": "row-\(index)"],
                    children: [FyreSubtreeNode(id: textID, kind: .text, textValue: "Initial \(index)")]
                )
            )
        }

        let rootSubtree = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(id: 2, kind: .element, tagName: "VStack", children: rowChildren),
            ]
        )

        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: rootSubtree)])
            ) == .applied
        )

        // Build a 200-op burst (100 text updates + 80 attribute updates + 10 controlState + 10 interactionStates).
        var burstOps: [RenderOp] = []
        burstOps.reserveCapacity(200)
        for index in 0..<100 {
            let textID = FyreNodeID(1000 + index * 2 + 1)
            burstOps.append(.setText(nodeID: textID, text: "Burst-\(index)"))
        }
        for index in 0..<80 {
            let rowID = FyreNodeID(1000 + index * 2)
            burstOps.append(.setAttribute(nodeID: rowID, name: "dataRevision", value: "\(index)"))
        }
        for index in 80..<90 {
            let rowID = FyreNodeID(1000 + index * 2)
            burstOps.append(.setControlState(nodeID: rowID, state: .numeric(value: Double(index))))
        }
        for index in 90..<100 {
            let rowID = FyreNodeID(1000 + index * 2)
            burstOps.append(.setInteractionStates(nodeID: rowID, states: [.hover]))
        }
        #expect(burstOps.count == 200)

        let burstCommit = RenderCommit(tabID: 1, sequence: 2, ops: burstOps)
        let clock = ContinuousClock()
        var applyResult: FyreNodeStore.ApplyResult = .sequenceGap(expected: 0, received: 0)
        let elapsed = clock.measure {
            applyResult = store.apply(burstCommit)
        }

        #expect(applyResult == .applied)
        #expect(elapsed < .milliseconds(4))
        #expect(try #require(store.node(for: 1001)).textValue == "Burst-0")
        #expect(try #require(store.node(for: 1199)).textValue == "Burst-99")
        #expect(try #require(store.node(for: 1158)).attributeValue(for: "dataRevision") == "79")
    }

    // MARK: - Subtree Collision, Cycle, Stale Reset & Control Sync Regressions

    @Test("insertSubtree rejects self re-insertion, ancestor re-insertion, and duplicate IDs inside subtree")
    func insertSubtreeRejectsCyclesAndInternalDuplicateIDs() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )
        #expect(store.nodeCount == 6)

        // 1. Self re-insertion (subtree root ID == parentID 2) is rejected.
        let selfCycle = FyreSubtreeNode(id: 2, kind: .element, tagName: "VStack")
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.insertSubtree(parentID: 2, previousSiblingID: nil, node: selfCycle)])
            ) == .applied
        )
        #expect(store.nodeCount == 6)
        #expect(store.node(for: 2)?.children.map(\.id) == [3, 5])

        // 2. Ancestor re-insertion (inserting document root 1 or VStack 2 under child 3) is rejected.
        let ancestorCycle = FyreSubtreeNode(
            id: 90,
            kind: .element,
            tagName: "HStack",
            children: [FyreSubtreeNode(id: 2, kind: .element, tagName: "VStack")]
        )
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 3, ops: [.insertSubtree(parentID: 3, previousSiblingID: nil, node: ancestorCycle)])
            ) == .applied
        )
        #expect(store.node(for: 90) == nil)
        #expect(store.nodeCount == 6)

        // 3. Duplicate node IDs inside the inserted subtree itself are rejected.
        let dupInternal = FyreSubtreeNode(
            id: 95,
            kind: .element,
            tagName: "HStack",
            children: [
                FyreSubtreeNode(id: 96, kind: .element, tagName: "Text"),
                FyreSubtreeNode(id: 96, kind: .element, tagName: "Text"),
            ]
        )
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 4, ops: [.insertSubtree(parentID: 2, previousSiblingID: nil, node: dupInternal)])
            ) == .applied
        )
        #expect(store.node(for: 95) == nil)
        #expect(store.node(for: 96) == nil)
        #expect(store.nodeCount == 6)
    }

    @Test("insertSubtree evicts colliding descendant IDs and preserves anchor when previousSiblingID is evicted")
    func insertSubtreeEvictsDescendantCollisionsAndPreservesAnchor() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )

        // Add third sibling 7 under VStack(2) -> children [3, 5, 7].
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: 5, node: FyreSubtreeNode(id: 7, kind: .element, tagName: "Text"))]
                )
            ) == .applied
        )
        let vstack = try #require(store.node(for: 2))
        #expect(vstack.children.map(\.id) == [3, 5, 7])

        // Replace node 5 with a subtree that also collides with node 4 (a descendant of node 3),
        // using previousSiblingID: 5 (which itself is evicted). Anchor must fall back to node 3 -> [3, 5, 7].
        let replacement = FyreSubtreeNode(
            id: 5,
            kind: .element,
            tagName: "HStack",
            children: [FyreSubtreeNode(id: 4, kind: .text, textValue: "Moved Leaf")]
        )
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [.insertSubtree(parentID: 2, previousSiblingID: 5, node: replacement)]
                )
            ) == .applied
        )

        #expect(vstack.children.map(\.id) == [3, 5, 7])
        #expect(store.node(for: 3)?.children.isEmpty == true)
        #expect(store.node(for: 4)?.parent === store.node(for: 5))
        #expect(store.node(for: 4)?.textValue == "Moved Leaf")
        #expect(store.node(for: 6) == nil)
    }

    @Test("Stale resetDocument commits with sequence <= lastSequence are rejected without mutating store")
    func staleResetDocumentRejected() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 2, ops: [.setText(nodeID: 4, text: "Current")])
            ) == .applied
        )

        let staleRoot = FyreSubtreeNode(id: 999, kind: .document)
        let staleEqual = store.apply(
            RenderCommit(tabID: 1, sequence: 2, ops: [.resetDocument(root: staleRoot)])
        )
        #expect(staleEqual == .sequenceGap(expected: 3, received: 2))
        #expect(store.root?.id == 1)
        #expect(store.node(for: 4)?.textValue == "Current")

        let staleLower = store.apply(
            RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: staleRoot)])
        )
        #expect(staleLower == .sequenceGap(expected: 3, received: 1))
        #expect(store.root?.id == 1)
    }

    @Test("setAttribute and removeAttribute synchronize controlState on form controls")
    func attributeMutationsSynchronizeControlState() throws {
        let store = FyreNodeStore()
        let controlsRoot = FyreSubtreeNode(
            id: 1,
            kind: .document,
            children: [
                FyreSubtreeNode(
                    id: 10,
                    kind: .element,
                    tagName: "TextField",
                    attributes: ["value": "Ada"],
                    controlState: .text(value: "Ada", selectionStart: 3, selectionEnd: 3)
                ),
                FyreSubtreeNode(
                    id: 11,
                    kind: .element,
                    tagName: "Toggle",
                    attributes: ["isOn": "true"],
                    controlState: .checked(true)
                ),
                FyreSubtreeNode(
                    id: 12,
                    kind: .element,
                    tagName: "Slider",
                    attributes: ["value": "50", "min": "0", "max": "100", "step": "5"],
                    controlState: .numeric(value: 50, min: 0, max: 100, step: 5)
                ),
                FyreSubtreeNode(
                    id: 13,
                    kind: .element,
                    tagName: "Picker",
                    attributes: ["selection": "a"],
                    controlState: .selection(values: ["a"])
                ),
                FyreSubtreeNode(
                    id: 14,
                    kind: .element,
                    tagName: "DisclosureGroup",
                    attributes: ["isExpanded": "false"],
                    controlState: .checked(false)
                ),
            ]
        )

        #expect(store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: controlsRoot)])) == .applied)

        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [
                        .setAttribute(nodeID: 10, name: "value", value: "Grace"),
                        .setAttribute(nodeID: 11, name: "isOn", value: "false"),
                        .setAttribute(nodeID: 12, name: "value", value: "75"),
                        .setAttribute(nodeID: 12, name: "max", value: "200"),
                        .setAttribute(nodeID: 13, name: "selection", value: "b"),
                        .setAttribute(nodeID: 14, name: "isExpanded", value: "true"),
                    ]
                )
            ) == .applied
        )

        #expect(store.node(for: 10)?.controlState == .text(value: "Grace", selectionStart: 3, selectionEnd: 3))
        #expect(store.node(for: 11)?.controlState == .checked(false))
        #expect(store.node(for: 12)?.controlState == .numeric(value: 75, min: 0, max: 200, step: 5))
        #expect(store.node(for: 13)?.controlState == .selection(values: ["b"]))
        #expect(store.node(for: 14)?.controlState == .checked(true))

        // Removing attributes also synchronizes controlState.
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [
                        .removeAttribute(nodeID: 10, name: "value"),
                        .removeAttribute(nodeID: 13, name: "selection"),
                        .removeAttribute(nodeID: 14, name: "isExpanded"),
                    ]
                )
            ) == .applied
        )
        #expect(store.node(for: 10)?.controlState == .text(value: "", selectionStart: nil, selectionEnd: nil))
        #expect(store.node(for: 13)?.controlState == .selection(values: []))
        #expect(store.node(for: 14)?.controlState == .checked(false))
    }

    @Test("Observable nodeCount tracks changes and setFocus rejects missing node IDs")
    func observableNodeCountAndSetFocusValidation() {
        let store = FyreNodeStore()
        let countChanged = ObservationFlag()
        withObservationTracking {
            _ = store.nodeCount
        } onChange: {
            countChanged.mark()
        }

        #expect(store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])) == .applied)
        #expect(countChanged.value == true)
        #expect(store.nodeCount == 6)

        // Setting focus to a valid node succeeds; setting to a missing node is ignored.
        #expect(store.apply(RenderCommit(tabID: 1, sequence: 2, ops: [.setFocus(nodeID: 3)])) == .applied)
        #expect(store.focusedNodeID == 3)
        #expect(store.apply(RenderCommit(tabID: 1, sequence: 3, ops: [.setFocus(nodeID: 99999)])) == .applied)
        #expect(store.focusedNodeID == 3)

        store.shrinkIfNeeded()
        #expect(store.node(for: 3) != nil)
    }

    @Test("Mutating unrelated attributes on a child does NOT invalidate parent nonTemplateChildren or stableRenderID")
    func observableParentIsolationOnChildAttributeMutation() throws {
        let store = FyreNodeStore()
        #expect(
            store.apply(
                RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: makeBasicTree())])
            ) == .applied
        )
        let vstack = try #require(store.node(for: 2))

        let parentInvalidated = ObservationFlag()
        withObservationTracking {
            let children = vstack.nonTemplateChildren()
            _ = children.map(\.stableRenderID)
        } onChange: {
            parentInvalidated.mark()
        }

        // Mutating style/value/disabled on child #3 must NOT invalidate parent container tracking.
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 2,
                    ops: [
                        .setAttribute(nodeID: 3, name: "style", value: "opacity(0.5)"),
                        .setAttribute(nodeID: 3, name: "value", value: "abc"),
                        .setAttribute(nodeID: 3, name: "disabled", value: "true"),
                    ]
                )
            ) == .applied
        )
        #expect(parentInvalidated.value == false)
        #expect(store.node(for: 3)?.isDisabled == true)

        // Mutating "template" on child #3 DOES invalidate parent container tracking.
        #expect(
            store.apply(
                RenderCommit(
                    tabID: 1,
                    sequence: 3,
                    ops: [.setAttribute(nodeID: 3, name: "template", value: "header")]
                )
            ) == .applied
        )
        #expect(parentInvalidated.value == true)
        #expect(vstack.nonTemplateChildren().map(\.id) == [5])
    }

    @Test("renderableNonTemplateChildren filters comments, templates, and whitespace text; duplicate stableRenderIDs disambiguate")
    func renderableChildrenAndDuplicateStableRenderIDDisambiguation() {
        let parent = FyreNode(
            id: 1,
            kind: .element,
            tagName: "VStack",
            children: [
                FyreNode(id: 2, kind: .comment, textValue: "ignored"),
                FyreNode(id: 3, kind: .template, tagName: "template"),
                FyreNode(id: 4, kind: .text, textValue: "   \n\t  "),
                FyreNode(id: 5, kind: .element, tagName: "Text", attributes: ["template": "header"]),
                FyreNode(id: 6, kind: .text, textValue: "Visible"),
                FyreNode(id: 7, kind: .element, tagName: "NavigationStack"),
                FyreNode(id: 8, kind: .element, tagName: "NavigationStack"),
                FyreNode(id: 9, kind: .element, tagName: "Text", attributes: ["id": "dup"]),
                FyreNode(id: 10, kind: .element, tagName: "Text", attributes: ["id": "dup"]),
            ]
        )

        #expect(parent.renderableNonTemplateChildren().map(\.id) == [6, 7, 8, 9, 10])

        let disambiguated = FyreNode.disambiguatedChildren(parent.nonTemplateChildren())
        let ids = disambiguated.map(\.renderID)
        #expect(Set(ids).count == ids.count)
        // First occurrence of each preserves its exact canonical stableRenderID.
        #expect(disambiguated.first(where: { $0.node.id == 7 })?.renderID == "el:NavigationStack")
        #expect(disambiguated.first(where: { $0.node.id == 8 })?.renderID != "el:NavigationStack")
        #expect(disambiguated.first(where: { $0.node.id == 9 })?.renderID == "el:Text:dup")
        #expect(disambiguated.first(where: { $0.node.id == 10 })?.renderID != "el:Text:dup")
    }

    @Test("Deep 2,500-node tree builds, snapshots, reconstructs, reads textContent, and tears down without stack overflow")
    func deepTreeIterativeOperationsSurviveWithoutStackOverflow() throws {
        let depth = 2_500
        var leaf = FyreSubtreeNode(id: FyreNodeID(depth + 1), kind: .text, textValue: "DeepEnd")
        for level in stride(from: depth, through: 1, by: -1) {
            leaf = FyreSubtreeNode(
                id: FyreNodeID(level),
                kind: level == 1 ? .document : .element,
                tagName: level == 1 ? "" : "VStack",
                children: [leaf]
            )
        }

        let store = FyreNodeStore()
        #expect(store.apply(RenderCommit(tabID: 1, sequence: 1, ops: [.resetDocument(root: leaf)])) == .applied)
        #expect(store.nodeCount == depth + 1)

        let root = try #require(store.root)
        #expect(root.textContent == "DeepEnd")

        let snapshot = root.frozenSnapshot()
        let rebuilt = snapshot.toFyreNode()
        #expect(rebuilt.textContent == "DeepEnd")
        rebuilt.unlinkSubtreeIteratively()

        store.reset()
        #expect(store.nodeCount == 0)
        #expect(store.root == nil)
    }
}

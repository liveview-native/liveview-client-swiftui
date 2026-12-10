import Foundation
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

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
}

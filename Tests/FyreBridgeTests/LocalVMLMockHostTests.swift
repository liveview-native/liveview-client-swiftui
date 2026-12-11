import Foundation
import Synchronization
import Testing
@testable import FyreBridge

private final class RecordingDelegate: FyreHostDelegate, Sendable {
    struct ConsoleEntry: Sendable, Equatable {
        let level: FyreConsoleLevel
        let message: String
    }

    struct FailureEntry: Sendable, Equatable {
        let tabID: FyreTabID
        let url: URL
        let errorDescription: String
    }

    private struct State: Sendable {
        var commits: [RenderCommit] = []
        var navigations: [FyreNavigationEvent] = []
        var dialogs: [FyreDialogRequest] = []
        var consoleEntries: [ConsoleEntry] = []
        var failures: [FailureEntry] = []
    }

    private let state = Mutex(State())

    var commits: [RenderCommit] { state.withLock { $0.commits } }
    var navigations: [FyreNavigationEvent] { state.withLock { $0.navigations } }
    var dialogs: [FyreDialogRequest] { state.withLock { $0.dialogs } }
    var consoleEntries: [ConsoleEntry] { state.withLock { $0.consoleEntries } }
    var failures: [FailureEntry] { state.withLock { $0.failures } }

    func hostDidEmitCommit(_ commit: RenderCommit) {
        state.withLock { $0.commits.append(commit) }
    }

    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
        state.withLock { $0.navigations.append(event) }
    }

    func hostDidRequestDialog(_ request: FyreDialogRequest) {
        state.withLock { $0.dialogs.append(request) }
    }

    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {
        state.withLock { $0.consoleEntries.append(ConsoleEntry(level: level, message: message)) }
    }

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        state.withLock {
            $0.failures.append(FailureEntry(tabID: tabID, url: url, errorDescription: errorDescription))
        }
    }
}

private func findElement(named tagName: String, in node: FyreSubtreeNode) -> FyreSubtreeNode? {
    if node.kind == .element && node.tagName == tagName {
        return node
    }
    for child in node.children {
        if let found = findElement(named: tagName, in: child) {
            return found
        }
    }
    return nil
}

@Suite("LocalVMLMockHost & LocalVMLParser Tests")
struct LocalVMLMockHostTests {
    @Test("Strict case-sensitive VML parsing preserves tag names, camelCase attributes, nested templates, and style")
    func caseSensitiveParsingNestedTemplatesAndStyle() throws {
        let vml = """
        <VStack spacing="12" style="padding: 16px; background-color: var(--surface-bg); font-weight: 600;">
          <Button action="saveItem" style="tint: #007AFF;">
            <Label template="label">
              <Image template="icon" systemName="star.fill" />
              <Text template="title">Save &amp; Continue</Text>
            </Label>
          </Button>
          <template id="rowTemplate">
            <HStack><Text>Row</Text></HStack>
          </template>
        </VStack>
        """

        var nextID: FyreNodeID = 1
        let document = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        #expect(document.id == 1)
        #expect(document.kind == .document)
        #expect(document.children.count == 1)
        #expect(nextID > 1)

        let vstack = try #require(document.children.first)
        #expect(vstack.kind == .element)
        #expect(vstack.tagName == "VStack")
        #expect(vstack.attributes["spacing"] == "12")
        #expect(vstack.attributes["style"] == "padding: 16px; background-color: var(--surface-bg); font-weight: 600;")
        #expect(vstack.children.count == 2)

        let button = vstack.children[0]
        #expect(button.tagName == "Button")
        #expect(button.attributes["action"] == "saveItem")
        #expect(button.attributes["style"] == "tint: #007AFF;")

        let label = try #require(button.children.first)
        #expect(label.tagName == "Label")
        #expect(label.attributes["template"] == "label")
        #expect(label.children.count == 2)

        let image = label.children[0]
        #expect(image.tagName == "Image")
        #expect(image.attributes["template"] == "icon")
        #expect(image.attributes["systemName"] == "star.fill")

        let textEl = label.children[1]
        #expect(textEl.tagName == "Text")
        #expect(textEl.attributes["template"] == "title")
        let textChild = try #require(textEl.children.first)
        #expect(textChild.kind == .text)
        #expect(textChild.textValue == "Save & Continue")

        let templateEl = vstack.children[1]
        #expect(templateEl.kind == .template)
        #expect(templateEl.tagName == "template")
        #expect(templateEl.attributes["id"] == "rowTemplate")
    }

    @Test("Infers initial FyreControlState for all built-in VML form controls")
    func formControlInitialStateInference() throws {
        let vml = """
        <Form>
          <TextField value="hello" selectionStart="1" selectionEnd="5" />
          <SecureField text="s3cr3t" />
          <TextEditor />
          <Toggle isOn="true" />
          <Slider value="42.5" min="0" max="100" step="0.5" />
          <Stepper value="3" lowerBound="1" upperBound="10" step="1" />
          <Picker selection="swift" />
          <TabView values="home, search, profile" />
          <DatePicker selection="2026-12-09T10:30:00Z" />
          <MultiDatePicker values="2026-12-09, 2026-12-10" />
          <ColorPicker value="#ff5500" />
          <Button disabled="true">Disabled</Button>
        </Form>
        """

        var nextID: FyreNodeID = 100
        let doc = try LocalVMLParser.parse(vml, startingNodeID: &nextID)
        let form = try #require(doc.children.first)

        let textField = try #require(findElement(named: "TextField", in: form))
        #expect(textField.controlState == .text(value: "hello", selectionStart: 1, selectionEnd: 5))

        let secureField = try #require(findElement(named: "SecureField", in: form))
        #expect(secureField.controlState == .text(value: "s3cr3t", selectionStart: nil, selectionEnd: nil))

        let textEditor = try #require(findElement(named: "TextEditor", in: form))
        #expect(textEditor.controlState == .text(value: "", selectionStart: nil, selectionEnd: nil))

        let toggle = try #require(findElement(named: "Toggle", in: form))
        #expect(toggle.controlState == .checked(true))
        #expect(toggle.interactionStates.contains(.checked))

        let slider = try #require(findElement(named: "Slider", in: form))
        #expect(slider.controlState == .numeric(value: 42.5, min: 0, max: 100, step: 0.5))

        let stepper = try #require(findElement(named: "Stepper", in: form))
        #expect(stepper.controlState == .numeric(value: 3, min: 1, max: 10, step: 1))

        let picker = try #require(findElement(named: "Picker", in: form))
        #expect(picker.controlState == .selection(values: ["swift"]))

        let tabView = try #require(findElement(named: "TabView", in: form))
        #expect(tabView.controlState == .selection(values: ["home", "search", "profile"]))

        let datePicker = try #require(findElement(named: "DatePicker", in: form))
        #expect(datePicker.controlState == .date(iso8601: "2026-12-09T10:30:00Z"))

        let multiDatePicker = try #require(findElement(named: "MultiDatePicker", in: form))
        #expect(multiDatePicker.controlState == .multiDate(iso8601Values: ["2026-12-09", "2026-12-10"]))

        let colorPicker = try #require(findElement(named: "ColorPicker", in: form))
        #expect(colorPicker.controlState == .color(cssValue: "#ff5500"))

        let button = try #require(findElement(named: "Button", in: form))
        #expect(button.controlState == .none)
        #expect(button.interactionStates.contains(.disabled))
    }

    @Test("Session history navigate, goBack, goForward, reload, and forward-stack truncation")
    func sessionHistoryNavigation() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        host.registerRoute("/home", vml: #"<VStack navigationTitle="Home"><Text>Home</Text></VStack>"#)
        host.registerRoute("/details", vml: #"<VStack navigationTitle="Details"><Text>Details</Text></VStack>"#)
        host.registerDynamicRoute("/item") { url in
            let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "id" })?.value ?? "0"
            return #"<VStack navigationTitle="Item \#(id)"><Text>Item \#(id)</Text></VStack>"#
        }

        let homeURL = try #require(URL(string: "https://fyre.local/home"))
        let detailsURL = try #require(URL(string: "https://fyre.local/details"))
        let itemURL = try #require(URL(string: "https://fyre.local/item?id=7"))

        let tabID = try await host.createTab(initialURL: homeURL, geometry: GeometrySnapshot())
        #expect(host.canGoBack(tabID: tabID) == false)
        #expect(host.canGoForward(tabID: tabID) == false)

        await host.navigate(tabID: tabID, url: detailsURL)
        #expect(host.canGoBack(tabID: tabID) == true)
        #expect(host.canGoForward(tabID: tabID) == false)

        #expect(delegate.navigations.count == 2)
        let homeNav = delegate.navigations[0]
        let detailsNav = delegate.navigations[1]
        #expect(homeNav.entryIndex == 0)
        #expect(homeNav.title == "Home")
        #expect(!homeNav.entryKey.isEmpty)
        #expect(detailsNav.entryIndex == 1)
        #expect(detailsNav.title == "Details")
        #expect(detailsNav.entryKey != homeNav.entryKey)

        // Go back to /home — restores original entryIndex and entryKey.
        await host.goBack(tabID: tabID)
        #expect(host.canGoBack(tabID: tabID) == false)
        #expect(host.canGoForward(tabID: tabID) == true)
        let backNav = try #require(delegate.navigations.last)
        #expect(backNav.url == homeURL)
        #expect(backNav.entryIndex == 0)
        #expect(backNav.entryKey == homeNav.entryKey)

        // Go forward to /details — restores original entryIndex and entryKey.
        await host.goForward(tabID: tabID)
        #expect(host.canGoBack(tabID: tabID) == true)
        #expect(host.canGoForward(tabID: tabID) == false)
        let forwardNav = try #require(delegate.navigations.last)
        #expect(forwardNav.url == detailsURL)
        #expect(forwardNav.entryIndex == 1)
        #expect(forwardNav.entryKey == detailsNav.entryKey)

        // Go back and navigate to a dynamic route — truncates old forward history.
        await host.goBack(tabID: tabID)
        await host.navigate(tabID: tabID, url: itemURL)
        #expect(host.canGoBack(tabID: tabID) == true)
        #expect(host.canGoForward(tabID: tabID) == false)
        let itemNav = try #require(delegate.navigations.last)
        #expect(itemNav.url == itemURL)
        #expect(itemNav.title == "Item 7")
        #expect(itemNav.entryIndex == 1)
        #expect(itemNav.entryKey != detailsNav.entryKey)

        // Reload preserves entryIndex and entryKey.
        await host.reload(tabID: tabID)
        let reloadNav = try #require(delegate.navigations.last)
        #expect(reloadNav.url == itemURL)
        #expect(reloadNav.entryIndex == itemNav.entryIndex)
        #expect(reloadNav.entryKey == itemNav.entryKey)
    }

    @Test("editControl and attributeMutation reflect as RenderCommits and onInput pushes live mutations")
    func inputReflectionAndResync() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let sheetURL = try #require(URL(string: "https://fyre.local/editor"))
        let initialCommit = try #require(
            host.loadVML(
                #"<VStack><TextField value="initial" /><Button id="save">Save</Button></VStack>"#,
                into: tabID,
                url: sheetURL,
                presentationHint: .sheet
            )
        )
        #expect(delegate.navigations.last?.presentationHint == .sheet)

        guard case let .resetDocument(initialRoot) = initialCommit.ops.first else {
            Issue.record("Expected resetDocument op")
            return
        }
        let field = try #require(findElement(named: "TextField", in: initialRoot))
        let button = try #require(findElement(named: "Button", in: initialRoot))

        // Register interactive handler that emits a live attribute mutation when Button is activated.
        host.onInput { host, tab, event in
            if case let .activate(nodeID) = event, nodeID == button.id {
                host.emitOps(tabID: tab, ops: [.setAttribute(nodeID: button.id, name: "saved", value: "true")])
            }
        }

        // Dispatch editControl -> automatically reflects as .setControlState commit.
        let editedState = FyreControlState.text(value: "updated text", selectionStart: 12, selectionEnd: 12)
        await host.dispatchInput(tabID: tabID, event: .editControl(nodeID: field.id, state: editedState))
        let editCommit = try #require(delegate.commits.last)
        #expect(editCommit.ops == [.setControlState(nodeID: field.id, state: editedState)])

        // Dispatch attributeMutation (set + remove) -> automatically reflects.
        await host.dispatchInput(
            tabID: tabID,
            event: .attributeMutation(nodeID: field.id, name: "placeholder", value: "Enter name", eventName: "change", detailJSON: nil)
        )
        #expect(delegate.commits.last?.ops == [.setAttribute(nodeID: field.id, name: "placeholder", value: "Enter name")])

        await host.dispatchInput(
            tabID: tabID,
            event: .attributeMutation(nodeID: field.id, name: "placeholder", value: nil, eventName: "change", detailJSON: nil)
        )
        #expect(delegate.commits.last?.ops == [.removeAttribute(nodeID: field.id, name: "placeholder")])

        // Dispatch activate -> triggers onInput handler without deadlock.
        await host.dispatchInput(tabID: tabID, event: .activate(nodeID: button.id))
        #expect(delegate.commits.last?.ops == [.setAttribute(nodeID: button.id, name: "saved", value: "true")])

        // requestResync emits a full resetDocument containing all reflected mutations.
        await host.requestResync(tabID: tabID)
        let resyncCommit = try #require(delegate.commits.last)
        guard case let .resetDocument(resyncedRoot) = resyncCommit.ops.first else {
            Issue.record("Expected resetDocument on resync")
            return
        }
        let resyncedField = try #require(findElement(named: "TextField", in: resyncedRoot))
        #expect(resyncedField.controlState == editedState)
        #expect(resyncedField.attributes["placeholder"] == nil)

        let resyncedButton = try #require(findElement(named: "Button", in: resyncedRoot))
        #expect(resyncedButton.attributes["saved"] == "true")
    }

    @Test("Malformed XML and missing routes report errors cleanly without mutating node ID cursor")
    func malformedXMLAndMissingRouteErrors() async throws {
        var nodeID: FyreNodeID = 50
        #expect(throws: LocalVMLParseError.emptyInput) {
            _ = try LocalVMLParser.parse("   \n  ", startingNodeID: &nodeID)
        }
        #expect(nodeID == 50)

        do {
            _ = try LocalVMLParser.parse("<VStack><Text>Unclosed</VStack>", startingNodeID: &nodeID)
            Issue.record("Expected XML parse error for mismatched tags")
        } catch let error as LocalVMLParseError {
            if case .xmlParseError = error {
                #expect(!error.description.isEmpty)
            } else {
                Issue.record("Expected .xmlParseError, got \(error)")
            }
        }
        #expect(nodeID == 50)

        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        // Malformed VML via loadVML reports to both console (.error) and hostDidFailNavigation.
        let badURL = try #require(URL(string: "https://fyre.local/broken"))
        let result = host.loadVML("<VStack><Text>Broken", into: tabID, url: badURL)
        #expect(result == nil)
        #expect(delegate.commits.isEmpty)
        #expect(delegate.consoleEntries.count == 1)
        #expect(delegate.consoleEntries.first?.level == .error)
        #expect(delegate.failures.count == 1)
        #expect(delegate.failures.first?.tabID == tabID)
        #expect(delegate.failures.first?.url == badURL)

        // Navigating to an unregistered route reports failure cleanly.
        let missingURL = try #require(URL(string: "https://fyre.local/does-not-exist"))
        await host.navigate(tabID: tabID, url: missingURL)
        #expect(delegate.failures.count == 2)
        #expect(delegate.failures.last?.url == missingURL)
    }

    @Test("Presentation hints (.replace, .popToRoot), comments/CDATA, and incremental emitOps resync")
    func presentationHintsAndIncrementalOpsResync() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let url1 = try #require(URL(string: "https://fyre.local/1"))
        let url2 = try #require(URL(string: "https://fyre.local/2"))
        let url3 = try #require(URL(string: "https://fyre.local/3"))

        _ = host.loadVML("<!-- intro --><VStack><Toggle checked=\"true\" /><Text><![CDATA[a < b]]></Text></VStack>", into: tabID, url: url1)
        #expect(delegate.navigations.last?.entryIndex == 0)

        let root1 = try #require(host.currentRoot(for: tabID))
        #expect(root1.children.first?.kind == .comment)
        let toggle = try #require(findElement(named: "Toggle", in: root1))
        #expect(toggle.controlState == .checked(true))
        #expect(toggle.interactionStates.contains(.checked))
        let textEl = try #require(findElement(named: "Text", in: root1))
        #expect(textEl.children.first?.textValue == "a < b")

        // Uncheck toggle and verify resync updates both controlState and .checked interaction state.
        await host.dispatchInput(tabID: tabID, event: .editControl(nodeID: toggle.id, state: .checked(false)))
        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(resynced) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        let updatedToggle = try #require(findElement(named: "Toggle", in: resynced))
        #expect(updatedToggle.controlState == .checked(false))
        #expect(!updatedToggle.interactionStates.contains(.checked))

        // Insert and remove subtree via emitOps, then verify resync reflects it.
        let vstack = try #require(findElement(named: "VStack", in: resynced))
        let inserted = FyreSubtreeNode(id: 900, kind: .element, tagName: "Badge", attributes: ["count": "5"])
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: nil, node: inserted),
            .setFocus(nodeID: 900)
        ])
        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(afterInsert) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        let foundBadge = try #require(findElement(named: "Badge", in: afterInsert))
        #expect(foundBadge.interactionStates.contains(.focus))

        host.emitOps(tabID: tabID, ops: [.removeNode(nodeID: 900)])
        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(afterRemove) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        #expect(findElement(named: "Badge", in: afterRemove) == nil)

        // Presentation hints: push -> replace -> popToRoot
        _ = host.loadVML("<VStack><Text>Two</Text></VStack>", into: tabID, url: url2, presentationHint: .push)
        #expect(delegate.navigations.last?.entryIndex == 1)

        _ = host.loadVML("<VStack><Text>Two Replaced</Text></VStack>", into: tabID, url: url2, presentationHint: .replace)
        #expect(delegate.navigations.last?.entryIndex == 1)
        #expect(delegate.navigations.last?.presentationHint == .replace)

        _ = host.loadVML("<VStack><Text>Root</Text></VStack>", into: tabID, url: url3, presentationHint: .popToRoot)
        #expect(delegate.navigations.last?.entryIndex == 0)
        #expect(host.canGoBack(tabID: tabID) == false)
        #expect(host.canGoForward(tabID: tabID) == false)
    }

    @Test("Concurrent loadVML/emitOps and re-entrant delegate callbacks deliver strictly FIFO with paired commit+navigation and unique node IDs")
    func concurrentFIFOOrderingAndUniqueNodeIDs() async throws {
        final class TimelineDelegate: FyreHostDelegate, Sendable {
            enum Entry: Sendable, Equatable {
                case commit(UInt64)
                case navigation(URL)
            }

            private struct State: Sendable {
                var timeline: [Entry] = []
                var commits: [RenderCommit] = []
                var activeDepth: Int = 0
                var maxActiveDepth: Int = 0
                var triggeredReentrant: Bool = false
            }

            let host: LocalVMLMockHost?
            let tabID: FyreTabID
            private let state = Mutex(State())

            init(host: LocalVMLMockHost? = nil, tabID: FyreTabID = 0) {
                self.host = host
                self.tabID = tabID
            }

            var timeline: [Entry] { state.withLock { $0.timeline } }
            var commits: [RenderCommit] { state.withLock { $0.commits } }
            var maxActiveDepth: Int { state.withLock { $0.maxActiveDepth } }

            func hostDidEmitCommit(_ commit: RenderCommit) {
                let shouldTrigger = state.withLock { state -> Bool in
                    state.activeDepth += 1
                    state.maxActiveDepth = max(state.maxActiveDepth, state.activeDepth)
                    state.commits.append(commit)
                    state.timeline.append(.commit(commit.sequence))
                    if host != nil, !state.triggeredReentrant, commit.sequence == 1 {
                        state.triggeredReentrant = true
                        return true
                    }
                    return false
                }
                if shouldTrigger, let host {
                    host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 1)])
                }
                state.withLock { $0.activeDepth -= 1 }
            }

            func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
                state.withLock { state in
                    state.activeDepth += 1
                    state.maxActiveDepth = max(state.maxActiveDepth, state.activeDepth)
                    state.timeline.append(.navigation(event.url))
                    state.activeDepth -= 1
                }
            }

            func hostDidRequestDialog(_ request: FyreDialogRequest) {}
            func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {}
            func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {}
        }

        // 1. Re-entrant emitOps from inside hostDidEmitCommit must NOT break the (commit, nav) pair or deadlock.
        let host1 = LocalVMLMockHost()
        let tab1 = try await host1.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let timeline1 = TimelineDelegate(host: host1, tabID: tab1)
        host1.delegate = timeline1
        let url1 = try #require(URL(string: "https://fyre.local/reentrant"))

        _ = host1.loadVML("<VStack><Text>Hello</Text></VStack>", into: tab1, url: url1)
        #expect(timeline1.maxActiveDepth == 1)
        #expect(timeline1.timeline == [.commit(1), .navigation(url1), .commit(2)])

        // 2. Concurrent loadVML across 8 tasks must preserve paired (commit, nav), monotonic sequences, and non-colliding node IDs.
        let host2 = LocalVMLMockHost()
        let tab2 = try await host2.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let timeline2 = TimelineDelegate()
        host2.delegate = timeline2

        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for step in 0..<10 {
                        let url = URL(string: "https://fyre.local/w\(worker)/s\(step)")!
                        _ = host2.loadVML(
                            "<VStack><Text>W\(worker)-S\(step)</Text></VStack>",
                            into: tab2,
                            url: url
                        )
                    }
                }
            }
        }

        let entries = timeline2.timeline
        #expect(entries.count == 160)
        // Every commit must be immediately followed by its navigation event, with sequences 1...80 in order.
        for i in 0..<80 {
            #expect(entries[i * 2] == .commit(UInt64(i + 1)))
            if case .navigation = entries[i * 2 + 1] {
                // ok
            } else {
                Issue.record("Expected navigation event immediately after commit \(i + 1)")
            }
        }

        // Verify zero node ID collisions across all 80 concurrently parsed document trees.
        var seenNodeIDs: Set<FyreNodeID> = []
        var totalNodes = 0
        for commit in timeline2.commits {
            guard case let .resetDocument(root) = commit.ops.first else {
                Issue.record("Expected resetDocument op")
                continue
            }
            var stack = [root]
            while let node = stack.popLast() {
                totalNodes += 1
                #expect(node.id != 0)
                let inserted = seenNodeIDs.insert(node.id).inserted
                #expect(inserted == true, "Duplicate node ID \(node.id) detected across concurrent loadVML commits")
                for child in node.children {
                    stack.append(child)
                }
            }
        }
        #expect(totalNodes == seenNodeIDs.count)

        // 3. Concurrent emitOps must deliver strictly monotonic sequences 1...200.
        let host3 = LocalVMLMockHost()
        let tab3 = try await host3.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let delegate3 = RecordingDelegate()
        host3.delegate = delegate3
        _ = host3.loadVML("<VStack><Text>Base</Text></VStack>", into: tab3)

        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for step in 0..<25 {
                        host3.emitOps(tabID: tab3, ops: [.setAttribute(nodeID: 2, name: "k\(worker)", value: "\(step)")])
                    }
                }
            }
        }
        #expect(delegate3.commits.map(\.sequence) == Array(UInt64(1)...UInt64(201)))
    }

    @Test("Concurrent goBack on [P0, P1, P2] advances 2 -> 1 -> 0 and racing reload never overwrites newer entry")
    func concurrentGoBackAndRacingReloadIntegrity() async throws {
        let p0 = try #require(URL(string: "https://fyre.local/p0"))
        let p1 = try #require(URL(string: "https://fyre.local/p1"))
        let p2 = try #require(URL(string: "https://fyre.local/p2"))

        // Repeat across multiple iterations to exercise thread scheduling interleavings.
        for _ in 0..<20 {
            let host = LocalVMLMockHost()
            let delegate = RecordingDelegate()
            host.delegate = delegate
            let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

            _ = host.loadVML("<VStack><Text>P0</Text></VStack>", into: tabID, url: p0)
            _ = host.loadVML("<VStack><Text>P1</Text></VStack>", into: tabID, url: p1)
            _ = host.loadVML("<VStack><Text>P2</Text></VStack>", into: tabID, url: p2)

            await withTaskGroup(of: Void.self) { group in
                group.addTask { await host.goBack(tabID: tabID) }
                group.addTask { await host.goBack(tabID: tabID) }
            }

            #expect(host.currentURL(for: tabID) == p0)
            #expect(host.canGoBack(tabID: tabID) == false)
            #expect(host.canGoForward(tabID: tabID) == true)
            #expect(delegate.navigations.last?.url == p0)
            #expect(delegate.navigations.last?.entryIndex == 0)
        }

        // Deterministic race: reload(/slow) starts resolving route, goBack() lands on /home, then /slow finishes.
        let raceHost = LocalVMLMockHost()
        let raceDelegate = RecordingDelegate()
        raceHost.delegate = raceDelegate

        let homeURL = try #require(URL(string: "https://fyre.local/home"))
        let slowURL = try #require(URL(string: "https://fyre.local/slow"))
        raceHost.registerRoute("/home", vml: #"<VStack navigationTitle="Home"><Text>Home</Text></VStack>"#)

        let (enteredStream, enteredContinuation) = AsyncStream<Void>.makeStream()
        let releaseSlow = DispatchSemaphore(value: 0)
        let shouldBlockSlow = Mutex(false)

        raceHost.registerDynamicRoute("/slow") { _ in
            let block = shouldBlockSlow.withLock { $0 }
            if block {
                enteredContinuation.yield()
                releaseSlow.wait()
            }
            return #"<VStack navigationTitle="Slow"><Text>Stale Reload</Text></VStack>"#
        }

        let tabID = try await raceHost.createTab(initialURL: homeURL, geometry: GeometrySnapshot())
        await raceHost.navigate(tabID: tabID, url: slowURL)
        #expect(raceHost.currentURL(for: tabID) == slowURL)

        // Arm the slow reload barrier and start reload concurrently.
        shouldBlockSlow.withLock { $0 = true }
        let reloadTask = Task.detached {
            await raceHost.reload(tabID: tabID)
        }

        // Wait until reload is inside the slow dynamic route handler, then goBack to /home.
        var enteredIterator = enteredStream.makeAsyncIterator()
        _ = await enteredIterator.next()
        enteredContinuation.finish()
        await raceHost.goBack(tabID: tabID)
        #expect(raceHost.currentURL(for: tabID) == homeURL)

        // Release the stale reload and wait for it to finish.
        releaseSlow.signal()
        await reloadTask.value

        // Stale reload must have aborted without overwriting /home.
        #expect(raceHost.currentURL(for: tabID) == homeURL)
        #expect(raceDelegate.navigations.last?.url == homeURL)
        #expect(raceDelegate.navigations.last?.title == "Home")
        let currentRoot = try #require(raceHost.currentRoot(for: tabID))
        let textEl = try #require(findElement(named: "Text", in: currentRoot))
        #expect(textEl.children.first?.textValue == "Home")
    }

    @Test("Atomic goHistory(tabID:delta:) jumps multi-step and preserves sheet/fullScreenCover hints")
    func atomicGoHistoryAndModalHintPreservation() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let url0 = try #require(URL(string: "https://fyre.local/0"))
        let url1 = try #require(URL(string: "https://fyre.local/1"))
        let url2 = try #require(URL(string: "https://fyre.local/2"))
        let url3 = try #require(URL(string: "https://fyre.local/3"))

        _ = host.loadVML("<VStack><Text>0</Text></VStack>", into: tabID, url: url0)
        _ = host.loadVML("<VStack><Text>1</Text></VStack>", into: tabID, url: url1, presentationHint: .push)
        _ = host.loadVML("<VStack><Text>2</Text></VStack>", into: tabID, url: url2, presentationHint: .sheet)
        _ = host.loadVML("<VStack><Text>3</Text></VStack>", into: tabID, url: url3, presentationHint: .fullScreenCover)

        let commitsBefore = delegate.commits.count
        let navsBefore = delegate.navigations.count

        // Jump back 2 steps atomically from index 3 -> index 1 (.push hint suppressed to nil).
        await host.goHistory(tabID: tabID, delta: -2)
        #expect(delegate.commits.count == commitsBefore + 1)
        #expect(delegate.navigations.count == navsBefore + 1)
        #expect(host.currentURL(for: tabID) == url1)
        #expect(delegate.navigations.last?.entryIndex == 1)
        #expect(delegate.navigations.last?.presentationHint == nil)

        // goForward into .sheet preserves .sheet presentationHint.
        await host.goForward(tabID: tabID)
        #expect(host.currentURL(for: tabID) == url2)
        #expect(delegate.navigations.last?.entryIndex == 2)
        #expect(delegate.navigations.last?.presentationHint == .sheet)

        // goForward into .fullScreenCover preserves .fullScreenCover presentationHint.
        await host.goForward(tabID: tabID)
        #expect(host.currentURL(for: tabID) == url3)
        #expect(delegate.navigations.last?.entryIndex == 3)
        #expect(delegate.navigations.last?.presentationHint == .fullScreenCover)

        // Zero and out-of-bounds/overflow deltas are safe no-ops.
        let countAfterModal = delegate.commits.count
        await host.goHistory(tabID: tabID, delta: 0)
        await host.goHistory(tabID: tabID, delta: -100)
        await host.goHistory(tabID: tabID, delta: Int.min)
        await host.goHistory(tabID: tabID, delta: Int.max)
        #expect(delegate.commits.count == countAfterModal)
        #expect(host.currentURL(for: tabID) == url3)
    }

    @Test("Deep 2,000-level tree mutation, resync, and FyreSubtreeNode equality avoid stack overflow")
    func deepTreeMutationResyncAndIterativeEquality() async throws {
        let depth = 2_000
        func makeDeepTree(leafText: String) -> FyreSubtreeNode {
            var current = FyreSubtreeNode(
                id: FyreNodeID(depth),
                kind: .text,
                textValue: leafText
            )
            for id in stride(from: depth - 1, through: 2, by: -1) {
                current = FyreSubtreeNode(
                    id: FyreNodeID(id),
                    kind: .element,
                    tagName: "VStack",
                    children: [current]
                )
            }
            return FyreSubtreeNode(id: 1, kind: .document, children: [current])
        }

        let rootA = makeDeepTree(leafText: "original")
        let rootB = makeDeepTree(leafText: "original")
        let rootC = makeDeepTree(leafText: "different")

        // Iterative Equatable must not stack-overflow at depth 2,000.
        #expect(rootA == rootB)
        #expect(rootA != rootC)

        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        host.emitOps(tabID: tabID, ops: [.resetDocument(root: rootA)])
        host.emitOps(tabID: tabID, ops: [
            .setText(nodeID: FyreNodeID(depth), text: "updated-deep-leaf"),
            .setAttribute(nodeID: FyreNodeID(depth - 1), name: "depth", value: "\(depth)"),
            .setFocus(nodeID: FyreNodeID(depth - 1)),
            .insertSubtree(
                parentID: FyreNodeID(depth - 1),
                previousSiblingID: FyreNodeID(depth),
                node: FyreSubtreeNode(id: FyreNodeID(depth + 1), kind: .text, textValue: "sibling")
            ),
        ])

        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(resynced) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument on resync")
            return
        }

        // Walk iteratively to the bottom of the 2,000-level tree.
        var cursor = resynced
        var levels = 1
        while let firstChild = cursor.children.first, cursor.id != FyreNodeID(depth - 1) {
            cursor = firstChild
            levels += 1
        }
        #expect(levels == depth - 1)
        #expect(cursor.id == FyreNodeID(depth - 1))
        #expect(cursor.attributes["depth"] == "\(depth)")
        #expect(cursor.interactionStates.contains(.focus))
        #expect(cursor.children.count == 2)
        #expect(cursor.children[0].textValue == "updated-deep-leaf")
        #expect(cursor.children[1].textValue == "sibling")

        // Remove the inserted deep sibling and verify currentRoot matches cleanly.
        host.emitOps(tabID: tabID, ops: [.removeNode(nodeID: FyreNodeID(depth + 1))])
        let afterRemove = try #require(host.currentRoot(for: tabID))
        var checkCursor = afterRemove
        while let firstChild = checkCursor.children.first, checkCursor.id != FyreNodeID(depth - 1) {
            checkCursor = firstChild
        }
        #expect(checkCursor.children.count == 1)
    }

    @Test("Post-shutdown rejection, restart via start(), closed-tab guards, and onDialogResponse")
    func shutdownClosedTabSafetyAndDialogResponseHook() async throws {
        struct DummyCapability: FyreCapabilityProvider {
            let capabilityID = "dummy"
        }

        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        let routeCalls = Mutex(0)
        host.registerDynamicRoute("/guarded") { _ in
            routeCalls.withLock { $0 += 1 }
            return "<VStack><Text>Guarded</Text></VStack>"
        }

        let inputCalls = Mutex(0)
        host.onInput { _, _, _ in
            inputCalls.withLock { $0 += 1 }
        }

        let dialogEvents = Mutex<[(UInt64, FyreDialogResponse)]>([])
        host.onDialogResponse { localHost, requestID, response in
            dialogEvents.withLock { $0.append((requestID, response)) }
            // Re-entrant call into host from onDialogResponse must not deadlock.
            localHost.emitConsole(level: .info, message: "dialog-\(requestID)")
        }

        await host.registerCapability(DummyCapability())

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        _ = host.loadVML("<VStack><Text>Open</Text></VStack>", into: tabID)

        // Dialog response hook fires outside lock and allows re-entrant host calls.
        await host.respondToDialog(requestID: 77, response: .accepted(text: "Yes"))
        let recordedDialogs = dialogEvents.withLock { $0 }
        #expect(recordedDialogs.count == 1)
        #expect(recordedDialogs.first?.0 == 77)
        #expect(recordedDialogs.first?.1 == .accepted(text: "Yes"))
        #expect(host.dialogResponse(for: 77) == .accepted(text: "Yes"))
        #expect(delegate.consoleEntries.last == .init(level: .info, message: "dialog-77"))

        // Close tab -> every per-tab operation must be a strict no-op before routes, parsing, input handlers, or delegate callbacks.
        await host.closeTab(tabID)
        let commitsBeforeClose = delegate.commits.count
        let navsBeforeClose = delegate.navigations.count
        let failuresBeforeClose = delegate.failures.count
        let consoleBeforeClose = delegate.consoleEntries.count

        let guardedURL = try #require(URL(string: "https://fyre.local/guarded"))
        await host.navigate(tabID: tabID, url: guardedURL)
        #expect(routeCalls.withLock { $0 } == 0)

        let loadResult = host.loadVML("<Broken", into: tabID, url: guardedURL)
        #expect(loadResult == nil)

        await host.dispatchInput(tabID: tabID, event: .activate(nodeID: 1))
        await host.dispatchInput(tabID: tabID, event: .editControl(nodeID: 1, state: .checked(true)))
        #expect(inputCalls.withLock { $0 } == 0)

        let emitResult = host.emitOps(tabID: tabID, ops: [.setFocus(nodeID: 1)])
        #expect(emitResult.sequence == 0)

        await host.requestResync(tabID: tabID)
        await host.reload(tabID: tabID)
        await host.goBack(tabID: tabID)
        await host.goForward(tabID: tabID)
        await host.goHistory(tabID: tabID, delta: -1)

        #expect(delegate.commits.count == commitsBeforeClose)
        #expect(delegate.navigations.count == navsBeforeClose)
        #expect(delegate.failures.count == failuresBeforeClose)
        #expect(delegate.consoleEntries.count == consoleBeforeClose)

        // Shutdown clears handlers/responses/capabilities and rejects createTab.
        await host.shutdown()
        #expect(host.isShutdown == true)
        #expect(host.dialogResponse(for: 77) == nil)

        await host.respondToDialog(requestID: 78, response: .dismissed)
        #expect(dialogEvents.withLock { $0.count } == 1)

        await #expect(throws: LocalVMLHostError.hostShutDown) {
            _ = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        }

        // Calling start() resets isShutdown and allows creating new tabs again.
        try await host.start()
        #expect(host.isShutdown == false)
        #expect(host.isStarted == true)
        let newTab = try await host.createTab(initialURL: guardedURL, geometry: GeometrySnapshot())
        #expect(host.currentURL(for: newTab) == guardedURL)
        #expect(routeCalls.withLock { $0 } == 1)
    }

    @Test("LocalVMLParser preserves inline spaces and CDATA whitespace, rejects DTD entities, validates finite numbers, respects Toggle isOn=false, and skips template titles")
    func parserHardeningAndTemplateTitleIsolation() async throws {
        // 1. Inline spaces between elements and before comments are preserved; multiline indentation is stripped.
        var nextID: FyreNodeID = 1
        let inlineDoc = try LocalVMLParser.parse(
            "<HStack><Text>A</Text> <Text>B</Text></HStack>",
            startingNodeID: &nextID
        )
        let hstack = try #require(inlineDoc.children.first)
        #expect(hstack.children.count == 3)
        #expect(hstack.children[0].tagName == "Text")
        #expect(hstack.children[1].kind == .text)
        #expect(hstack.children[1].textValue == " ")
        #expect(hstack.children[2].tagName == "Text")

        let commentSpaceDoc = try LocalVMLParser.parse(
            "<Text>   <!-- c --></Text>",
            startingNodeID: &nextID
        )
        let textWithComment = try #require(commentSpaceDoc.children.first)
        #expect(textWithComment.children.count == 2)
        #expect(textWithComment.children[0].kind == .text)
        #expect(textWithComment.children[0].textValue == "   ")
        #expect(textWithComment.children[1].kind == .comment)

        let crlfIndentDoc = try LocalVMLParser.parse(
            "<VStack>\r\n  <Text>One</Text>\r\n  <Text>Two</Text>\r\n</VStack>",
            startingNodeID: &nextID
        )
        let vstack = try #require(crlfIndentDoc.children.first)
        #expect(vstack.children.count == 2)

        // 2. CDATA whitespace/newlines are NEVER stripped.
        let cdataDoc = try LocalVMLParser.parse(
            "<VStack><Text id=\"nl\"><![CDATA[\n]]></Text><Text id=\"sp\"><![CDATA[ ]]></Text></VStack>",
            startingNodeID: &nextID
        )
        let cdataStack = try #require(cdataDoc.children.first)
        #expect(cdataStack.children[0].children.first?.textValue == "\n")
        #expect(cdataStack.children[1].children.first?.textValue == " ")

        // 3. DTD internal, external, and unparsed entity declarations are rejected without advancing startingNodeID.
        let dtdPayloads = [
            #"<!DOCTYPE root [<!ENTITY lol "lol">]><VStack><Text>&lol;</Text></VStack>"#,
            #"<!DOCTYPE root [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><VStack><Text>&xxe;</Text></VStack>"#,
            #"<!DOCTYPE root [<!ENTITY logo SYSTEM "http://example.com/logo.gif" NDATA gif>]><VStack />"#,
        ]
        for payload in dtdPayloads {
            var cursorID: FyreNodeID = 42
            do {
                _ = try LocalVMLParser.parse(payload, startingNodeID: &cursorID)
                Issue.record("Expected DTD entity payload to be rejected: \(payload)")
            } catch let error as LocalVMLParseError {
                if case .xmlParseError = error {
                    // Expected
                } else {
                    Issue.record("Expected .xmlParseError for DTD entity, got \(error)")
                }
            }
            #expect(cursorID == 42)
        }

        // 4. Non-finite / hex floats rejected in Slider/Stepper; Toggle isOn="false" is NOT overridden by checked="true".
        var formID: FyreNodeID = 1
        let formDoc = try LocalVMLParser.parse(
            """
            <Form>
              <Slider value="nan" min="-inf" max="inf" step="0x1p2" />
              <Stepper value="0X10" lowerBound="NaN" upperBound="Infinity" step="-0x1.5p1" />
              <Toggle isOn="false" checked="true" />
            </Form>
            """,
            startingNodeID: &formID
        )
        let form = try #require(formDoc.children.first)
        let slider = try #require(findElement(named: "Slider", in: form))
        #expect(slider.controlState == .numeric(value: 0, min: nil, max: nil, step: nil))

        let stepper = try #require(findElement(named: "Stepper", in: form))
        #expect(stepper.controlState == .numeric(value: 0, min: nil, max: nil, step: nil))

        let toggle = try #require(findElement(named: "Toggle", in: form))
        #expect(toggle.controlState == .checked(false))
        #expect(!toggle.interactionStates.contains(.checked))

        // 5. extractTitle skips <template> subtrees.
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        _ = host.loadVML(
            #"<VStack><template><title>Hidden Template Title</title><VStack navigationTitle="Hidden Nav" /></template><title>Visible Title</title></VStack>"#,
            into: tabID
        )
        #expect(delegate.navigations.last?.title == "Visible Title")

        _ = host.loadVML(
            #"<VStack><template><title>Only In Template</title></template><Text>Body</Text></VStack>"#,
            into: tabID
        )
        #expect(delegate.navigations.last?.title == nil)
    }

    @Test("insertSubtree detaches duplicate root and descendant IDs, and emitOps advances nextNodeID safely past UInt64.max")
    func insertSubtreeDuplicateDetachmentAndNodeIDAdvance() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        _ = host.loadVML("<VStack><Text>Initial</Text></VStack>", into: tabID)
        let root = try #require(host.currentRoot(for: tabID))
        let vstack = try #require(findElement(named: "VStack", in: root))

        // Insert node 500 with child 501.
        let subtreeA = FyreSubtreeNode(
            id: 500,
            kind: .element,
            tagName: "Group",
            children: [FyreSubtreeNode(id: 501, kind: .element, tagName: "Badge")]
        )
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: nil, node: subtreeA)
        ])

        // Re-inserting node 500 detaches the stale 500 (and evicts stale descendant 501).
        let replacement500 = FyreSubtreeNode(id: 500, kind: .element, tagName: "ReplacedGroup")
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: nil, node: replacement500)
        ])
        let afterReplace = try #require(host.currentRoot(for: tabID))
        let vstackAfterReplace = try #require(findElement(named: "VStack", in: afterReplace))
        #expect(vstackAfterReplace.children.filter { $0.id == 500 }.count == 1)
        #expect(findElement(named: "ReplacedGroup", in: afterReplace) != nil)
        #expect(findElement(named: "Badge", in: afterReplace) == nil)

        // Inserting node 600 with descendant ID 500 detaches existing 500 from VStack before inserting under 600.
        let movedWrapper = FyreSubtreeNode(
            id: 600,
            kind: .element,
            tagName: "Wrapper",
            children: [FyreSubtreeNode(id: 500, kind: .element, tagName: "MovedChild")]
        )
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: nil, node: movedWrapper)
        ])
        let afterMove = try #require(host.currentRoot(for: tabID))
        let vstackAfterMove = try #require(findElement(named: "VStack", in: afterMove))
        // 500 must no longer be a direct child of VStack; it must exist only under Wrapper(600).
        #expect(vstackAfterMove.children.contains { $0.id == 500 } == false)
        let wrapper = try #require(findElement(named: "Wrapper", in: afterMove))
        #expect(wrapper.children.map(\.id) == [500])

        // Next loadVML must allocate IDs > 600 (advanced by emitOps).
        let commitAfter600 = try #require(host.loadVML("<VStack><Text>Fresh</Text></VStack>", into: tabID))
        guard case let .resetDocument(freshRoot) = commitAfter600.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        #expect(freshRoot.id > 600)

        // Inserting UInt64.max must not wrap nextNodeID to 0 or get stuck at UInt64.max.
        let freshVStack = try #require(findElement(named: "VStack", in: freshRoot))
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(
                parentID: freshVStack.id,
                previousSiblingID: nil,
                node: FyreSubtreeNode(id: UInt64.max, kind: .element, tagName: "MaxNode")
            )
        ])
        let commitAfterMax = try #require(host.loadVML("<VStack><Text>AfterMax</Text></VStack>", into: tabID))
        guard case let .resetDocument(afterMaxRoot) = commitAfterMax.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        var stack = [afterMaxRoot]
        while let node = stack.popLast() {
            #expect(node.id != 0)
            for child in node.children {
                stack.append(child)
            }
        }

        // Also test UInt64.max - 1 advancing nextNodeID to UInt64.max and wrapping cleanly on next loadVML.
        let afterMaxVStack = try #require(findElement(named: "VStack", in: afterMaxRoot))
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(
                parentID: afterMaxVStack.id,
                previousSiblingID: nil,
                node: FyreSubtreeNode(id: UInt64.max - 1, kind: .element, tagName: "NearMaxNode")
            )
        ])
        let commitAfterNearMax = try #require(host.loadVML("<VStack><Text>WrappedCleanly</Text></VStack>", into: tabID))
        guard case let .resetDocument(wrappedRoot) = commitAfterNearMax.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        #expect(wrappedRoot.id == 1)
    }

    @Test("XML Processing Instruction DTD bypass and ATTLIST/ENTITY/ELEMENT/NOTATION declarations are rejected (P0-3)")
    func xmlProcessingInstructionDTDBypassRejected() throws {
        let disallowedPayloads = [
            #"<?pi <!-- ?><!DOCTYPE root [<!ATTLIST VStack evil CDATA "injected">]><VStack/>"#,
            #"<?pi <![CDATA[ ?><!DOCTYPE root [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><VStack><Text>&xxe;</Text></VStack>"#,
            #"<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE root [<!ATTLIST VStack evil CDATA "x">]><VStack/>"#,
            #"<?xml version="1.0"?><!DOCTYPE root [<!ELEMENT VStack ANY>]><VStack/>"#,
            #"<?pi data ?><!DOCTYPE root [<!NOTATION gif SYSTEM "image/gif">]><VStack/>"#,
            #"<?pi unterminated <VStack/>"#,
        ]

        for payload in disallowedPayloads {
            var cursorID: FyreNodeID = 77
            do {
                _ = try LocalVMLParser.parse(payload, startingNodeID: &cursorID)
                Issue.record("Expected DTD/PI bypass payload to be rejected: \(payload)")
            } catch let error as LocalVMLParseError {
                if case .xmlParseError = error {
                    // Expected
                } else {
                    Issue.record("Expected .xmlParseError for payload '\(payload)', got \(error)")
                }
            }
            #expect(cursorID == 77)
        }

        // Valid XML declaration/PI, comments containing `<!DOCTYPE>`, and CDATA containing `<!DOCTYPE>` remain allowed.
        var validID: FyreNodeID = 1
        let cleanDoc = try LocalVMLParser.parse(
            #"<?xml version="1.0" encoding="UTF-8"?><!-- <!DOCTYPE fake> --><VStack><Text><![CDATA[<!DOCTYPE literal>]]></Text></VStack>"#,
            startingNodeID: &validID
        )
        let textEl = try #require(findElement(named: "Text", in: cleanDoc))
        #expect(textEl.children.first?.textValue == "<!DOCTYPE literal>")
    }

    @Test("Duplicate intra-subtree node IDs (32-level DAG and self/2-node cycles) are rejected without Mutex deadlock or expansion (P0-4)")
    func duplicateIntraSubtreeIDsAndDAGRejectedWithoutDeadlock() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        _ = host.loadVML("<VStack><Text>Baseline</Text></VStack>", into: tabID)
        let baselineRoot = try #require(host.currentRoot(for: tabID))
        let baselineVStack = try #require(findElement(named: "VStack", in: baselineRoot))

        // 1. Build a 32-level DAG (2 duplicate-ID children per level -> naive materialization would expand to ~8.5B nodes).
        var dagNode = FyreSubtreeNode(id: 5032, kind: .text, textValue: "Leaf")
        for level in stride(from: 31, through: 0, by: -1) {
            dagNode = FyreSubtreeNode(
                id: FyreNodeID(5000 + level),
                kind: level == 0 ? .document : .element,
                tagName: level == 0 ? "" : "VStack",
                children: [dagNode, dagNode]
            )
        }

        host.emitOps(tabID: tabID, ops: [.resetDocument(root: dagNode)])
        // Baseline tree must remain intact and materialize/resync instantly.
        let afterDAGReset = try #require(host.currentRoot(for: tabID))
        #expect(afterDAGReset.id == baselineRoot.id)
        await host.requestResync(tabID: tabID)
        #expect(delegate.commits.last != nil)

        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: baselineVStack.id, previousSiblingID: nil, node: dagNode)
        ])
        let afterDAGInsert = try #require(host.currentRoot(for: tabID))
        #expect(afterDAGInsert == baselineRoot)

        // 2. Self-child cycle (Node 10 -> Node 10) and 2-node cycle (900 -> 901 -> 900).
        let selfCycle = FyreSubtreeNode(
            id: 10,
            kind: .element,
            tagName: "VStack",
            children: [FyreSubtreeNode(id: 10, kind: .element, tagName: "Text")]
        )
        let twoNodeCycle = FyreSubtreeNode(
            id: 900,
            kind: .element,
            tagName: "VStack",
            children: [
                FyreSubtreeNode(
                    id: 901,
                    kind: .element,
                    tagName: "HStack",
                    children: [FyreSubtreeNode(id: 900, kind: .element, tagName: "Text")]
                )
            ]
        )

        host.emitOps(tabID: tabID, ops: [.resetDocument(root: selfCycle)])
        host.emitOps(tabID: tabID, ops: [.insertSubtree(parentID: baselineVStack.id, previousSiblingID: nil, node: selfCycle)])
        host.emitOps(tabID: tabID, ops: [.insertSubtree(parentID: baselineVStack.id, previousSiblingID: nil, node: twoNodeCycle)])

        // Follow-up conflicting insert targeting node 10 / 900 must complete without Mutex deadlock.
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: baselineVStack.id, previousSiblingID: nil, node: FyreSubtreeNode(id: 10, kind: .element, tagName: "Clean"))
        ])
        let finalRoot = try #require(host.currentRoot(for: tabID))
        #expect(findElement(named: "Clean", in: finalRoot)?.id == 10)
        #expect(findElement(named: "Text", in: finalRoot)?.children.first?.textValue == "Baseline")
    }

    @Test("Re-entrant capability getter, capability deinit, and route deinit do not deadlock LocalVMLMockHost Mutex (P0-5)")
    func reentrantCapabilityAndRouteDeinitNeverDeadlock() async throws {
        final class AtomicCounterBox: Sendable {
            private let storage = Mutex<Int>(0)
            var value: Int { storage.withLock { $0 } }
            func increment() { storage.withLock { $0 += 1 } }
        }

        final class ReentrantLocalCapability: FyreCapabilityProvider, Sendable {
            private let id: String
            private let host: LocalVMLMockHost
            private let getterCount: AtomicCounterBox
            private let deinitCount: AtomicCounterBox

            init(id: String, host: LocalVMLMockHost, getterCount: AtomicCounterBox, deinitCount: AtomicCounterBox) {
                self.id = id
                self.host = host
                self.getterCount = getterCount
                self.deinitCount = deinitCount
            }

            var capabilityID: String {
                _ = host.isStarted
                host.emitConsole(level: .debug, message: "local-getter-\(id)")
                getterCount.increment()
                return id
            }

            deinit {
                _ = host.isShutdown
                host.emitConsole(level: .debug, message: "local-deinit-\(id)")
                deinitCount.increment()
            }
        }

        final class ReentrantRouteToken: Sendable {
            private let host: LocalVMLMockHost
            private let deinitCount: AtomicCounterBox

            init(host: LocalVMLMockHost, deinitCount: AtomicCounterBox) {
                self.host = host
                self.deinitCount = deinitCount
            }

            deinit {
                _ = host.isStarted
                deinitCount.increment()
            }
        }

        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        try await host.start()

        let getterCount = AtomicCounterBox()
        let capDeinitCount = AtomicCounterBox()
        let routeDeinitCount = AtomicCounterBox()

        do {
            let cap1 = ReentrantLocalCapability(id: "cap", host: host, getterCount: getterCount, deinitCount: capDeinitCount)
            await host.registerCapability(cap1)
            let cap2 = ReentrantLocalCapability(id: "cap", host: host, getterCount: getterCount, deinitCount: capDeinitCount)
            await host.registerCapability(cap2)
        }
        #expect(capDeinitCount.value == 1)

        await host.unregisterCapability(id: "cap")
        #expect(capDeinitCount.value == 2)

        do {
            let token = ReentrantRouteToken(host: host, deinitCount: routeDeinitCount)
            host.registerDynamicRoute("/reentrant-route") { _ in
                _ = token
                return "<VStack><Text>Dynamic</Text></VStack>"
            }
        }
        // Replacing dynamic route with static route must destroy closure token outside lock.
        host.registerRoute("/reentrant-route", vml: "<VStack><Text>Static</Text></VStack>")
        #expect(routeDeinitCount.value == 1)

        do {
            let cap3 = ReentrantLocalCapability(id: "cap-shutdown", host: host, getterCount: getterCount, deinitCount: capDeinitCount)
            await host.registerCapability(cap3)
        }
        await host.shutdown()
        #expect(getterCount.value == 3)
        #expect(capDeinitCount.value == 3)
    }

    @Test("navigate historyGeneration guard prevents stale slow routes (success or failure) from clobbering newer navigation (P1-17)")
    func navigateHistoryGenerationGuardPreventsStaleOverwrite() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate

        let homeURL = try #require(URL(string: "https://fyre.local/home"))
        let fastURL = try #require(URL(string: "https://fyre.local/fast"))
        let slowOKURL = try #require(URL(string: "https://fyre.local/slow-ok"))
        let slowBadURL = try #require(URL(string: "https://fyre.local/slow-bad"))

        host.registerRoute("/home", vml: #"<VStack navigationTitle="Home"><Text>Home</Text></VStack>"#)
        host.registerRoute("/fast", vml: #"<VStack navigationTitle="Fast"><Text>Fast</Text></VStack>"#)

        // 1. Slow valid route superseded by fast navigation must NOT overwrite /fast.
        let (enteredOKStream, enteredOKCont) = AsyncStream<Void>.makeStream()
        let releaseOK = DispatchSemaphore(value: 0)
        host.registerDynamicRoute("/slow-ok") { _ in
            enteredOKCont.yield()
            releaseOK.wait()
            return #"<VStack navigationTitle="Slow"><Text>Stale Slow</Text></VStack>"#
        }

        let tabID = try await host.createTab(initialURL: homeURL, geometry: GeometrySnapshot())
        let slowOKTask = Task.detached {
            await host.navigate(tabID: tabID, url: slowOKURL)
        }
        var okIter = enteredOKStream.makeAsyncIterator()
        _ = await okIter.next()
        enteredOKCont.finish()

        await host.navigate(tabID: tabID, url: fastURL)
        #expect(host.currentURL(for: tabID) == fastURL)

        releaseOK.signal()
        await slowOKTask.value

        #expect(host.currentURL(for: tabID) == fastURL)
        #expect(delegate.navigations.last?.url == fastURL)
        let rootAfterOK = try #require(host.currentRoot(for: tabID))
        #expect(findElement(named: "Text", in: rootAfterOK)?.children.first?.textValue == "Fast")

        // 2. Slow malformed route superseded by /home must NOT emit stale navigation failure or console error.
        let failuresBefore = delegate.failures.count
        let consoleBefore = delegate.consoleEntries.count
        let (enteredBadStream, enteredBadCont) = AsyncStream<Void>.makeStream()
        let releaseBad = DispatchSemaphore(value: 0)
        host.registerDynamicRoute("/slow-bad") { _ in
            enteredBadCont.yield()
            releaseBad.wait()
            return "<VStack><Broken"
        }

        let slowBadTask = Task.detached {
            await host.navigate(tabID: tabID, url: slowBadURL)
        }
        var badIter = enteredBadStream.makeAsyncIterator()
        _ = await badIter.next()
        enteredBadCont.finish()

        await host.navigate(tabID: tabID, url: homeURL)
        releaseBad.signal()
        await slowBadTask.value

        #expect(host.currentURL(for: tabID) == homeURL)
        #expect(delegate.failures.count == failuresBefore)
        #expect(delegate.consoleEntries.count == consoleBefore)
    }

    @Test("MutableTree preserves insertion anchor when previousSiblingID is evicted as a conflict (P1-18)")
    func mutableTreePreservesEvictedAnchorOrder() async throws {
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        _ = host.loadVML(
            #"<VStack><Text id="a">A</Text><Text id="b">B</Text><Text id="c">C</Text></VStack>"#,
            into: tabID
        )
        let initialRoot = try #require(host.currentRoot(for: tabID))
        let vstack = try #require(findElement(named: "VStack", in: initialRoot))
        #expect(vstack.children.count == 3)
        let idA = vstack.children[0].id
        let idB = vstack.children[1].id
        let idC = vstack.children[2].id

        // Replace middle node B using previousSiblingID == idB (which itself is evicted).
        // Anchor must fall back to surviving predecessor A -> [idA, idB, idC].
        let replacedB = FyreSubtreeNode(id: idB, kind: .element, tagName: "Text", attributes: ["id": "b-replaced"])
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: idB, node: replacedB)
        ])

        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(resyncedMid) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument on resync")
            return
        }
        let vstackMid = try #require(findElement(named: "VStack", in: resyncedMid))
        #expect(vstackMid.children.map(\.id) == [idA, idB, idC])
        #expect(vstackMid.children[1].attributes["id"] == "b-replaced")

        // Replace first node A using previousSiblingID == idA (no earlier surviving predecessor -> prepend at index 0).
        let replacedA = FyreSubtreeNode(id: idA, kind: .element, tagName: "Text", attributes: ["id": "a-replaced"])
        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: vstack.id, previousSiblingID: idA, node: replacedA)
        ])
        let rootAfterFirst = try #require(host.currentRoot(for: tabID))
        let vstackFirst = try #require(findElement(named: "VStack", in: rootAfterFirst))
        #expect(vstackFirst.children.map(\.id) == [idA, idB, idC])
        #expect(vstackFirst.children[0].attributes["id"] == "a-replaced")
    }

    @Test("closeTab purges pendingDeliveries for closed tab; dispatchInput/respondToDialog stop mid-loop after close/shutdown; emitDialog/registerCapability guarded (P1-19, P1-20)")
    func closeTabQueuePurgeMidLoopStopAndShutdownGuards() async throws {
        // 1. closeTab purges queued pendingDeliveries for tabA while delivering tabB.
        final class LocalQueuePurgeDelegate: FyreHostDelegate, Sendable {
            private struct State: Sendable {
                var delivered: [(FyreTabID, UInt64)] = []
                var triggered: Bool = false
            }
            let host: LocalVMLMockHost
            let tabA: FyreTabID
            let tabB: FyreTabID
            private let state = Mutex(State())

            init(host: LocalVMLMockHost, tabA: FyreTabID, tabB: FyreTabID) {
                self.host = host
                self.tabA = tabA
                self.tabB = tabB
            }

            var delivered: [(FyreTabID, UInt64)] { state.withLock { $0.delivered } }

            func hostDidEmitCommit(_ commit: RenderCommit) {
                let shouldTrigger = state.withLock { s -> Bool in
                    s.delivered.append((commit.tabID, commit.sequence))
                    if !s.triggered && commit.tabID == tabA && commit.sequence == 1 {
                        s.triggered = true
                        return true
                    }
                    return false
                }
                if shouldTrigger {
                    host.emitOps(tabID: tabA, ops: [.setFocus(nodeID: 2)])
                    host.emitOps(tabID: tabB, ops: [.setFocus(nodeID: 3)])
                    let closed = DispatchSemaphore(value: 0)
                    let hostRef = host
                    let tabToClose = tabA
                    Task.detached {
                        await hostRef.closeTab(tabToClose)
                        closed.signal()
                    }
                    closed.wait()
                }
            }

            func hostDidEmitNavigation(_ event: FyreNavigationEvent) {}
            func hostDidRequestDialog(_ request: FyreDialogRequest) {}
            func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {}
            func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {}
        }

        let purgeHost = LocalVMLMockHost()
        let tabA = try await purgeHost.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let tabB = try await purgeHost.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let purgeDelegate = LocalQueuePurgeDelegate(host: purgeHost, tabA: tabA, tabB: tabB)
        purgeHost.delegate = purgeDelegate

        purgeHost.emitOps(tabID: tabA, ops: [.setFocus(nodeID: 1)])
        let delivered = purgeDelegate.delivered
        #expect(delivered.count == 2)
        #expect(delivered[0].0 == tabA && delivered[0].1 == 1)
        #expect(delivered[1].0 == tabB && delivered[1].1 == 1)

        // 2. Mid-loop closeTab stops remaining onInput handlers; mid-loop shutdown stops remaining onDialogResponse handlers.
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let secondInputCalled = Mutex(false)
        host.onInput { localHost, tab, _ in
            let closed = DispatchSemaphore(value: 0)
            Task.detached {
                await localHost.closeTab(tab)
                closed.signal()
            }
            closed.wait()
        }
        host.onInput { _, _, _ in
            secondInputCalled.withLock { $0 = true }
        }
        await host.dispatchInput(tabID: tabID, event: .activate(nodeID: 1))
        #expect(secondInputCalled.withLock { $0 } == false)

        // emitDialog on closed tab is ignored.
        host.emitDialog(FyreDialogRequest(id: 90, tabID: tabID, kind: .alert(message: "Closed tab")))
        #expect(delegate.dialogs.isEmpty)

        let secondDialogCalled = Mutex(false)
        host.onDialogResponse { localHost, _, _ in
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                await localHost.shutdown()
                done.signal()
            }
            done.wait()
        }
        host.onDialogResponse { _, _, _ in
            secondDialogCalled.withLock { $0 = true }
        }
        await host.respondToDialog(requestID: 91, response: .accepted(text: nil))
        #expect(secondDialogCalled.withLock { $0 } == false)
        #expect(host.isShutdown == true)

        // Post-shutdown emitDialog & registerCapability are ignored cleanly.
        struct IgnoredCap: FyreCapabilityProvider { let capabilityID = "ignored" }
        await host.registerCapability(IgnoredCap())
        host.emitDialog(FyreDialogRequest(id: 92, tabID: tabID, kind: .alert(message: "Shutdown")))
        #expect(delegate.dialogs.isEmpty)
    }

    @Test("DisclosureGroup inference, unified boolAttribute rules, MutableTree attribute sync, modal hint replace preservation, and reload filtering (P1-21)")
    func disclosureGroupBoolSemanticsMutableTreeSyncAndModalHintFixes() async throws {
        var nextID: FyreNodeID = 1
        let parsed = try LocalVMLParser.parse(
            """
            <VStack>
              <DisclosureGroup id="dg-open" isExpanded="true"><Text>Open</Text></DisclosureGroup>
              <DisclosureGroup id="dg-closed" isExpanded="false"><Text>Closed</Text></DisclosureGroup>
              <Toggle id="tog-upper" isOn="FALSE" />
              <Button id="btn-empty-disabled" disabled="">Disabled</Button>
            </VStack>
            """,
            startingNodeID: &nextID
        )
        let vstack = try #require(parsed.children.first)
        let dgOpen = vstack.children[0]
        let dgClosed = vstack.children[1]
        let togUpper = vstack.children[2]
        let btnEmptyDisabled = vstack.children[3]

        #expect(dgOpen.controlState == .checked(true))
        #expect(dgOpen.interactionStates.contains(.checked))
        #expect(dgClosed.controlState == .checked(false))
        #expect(!dgClosed.interactionStates.contains(.checked))
        // Strict case-sensitive HTML boolean semantics: only exact "false" is false.
        #expect(togUpper.controlState == .checked(true))
        #expect(togUpper.interactionStates.contains(.checked))
        // Empty disabled="" evaluates to true.
        #expect(btnEmptyDisabled.interactionStates.contains(.disabled))

        // MutableTree attribute mutations keep controlState & interactionStates synchronized across requestResync.
        let host = LocalVMLMockHost()
        let delegate = RecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        _ = host.loadVML(
            """
            <VStack>
              <DisclosureGroup id="dg" isExpanded="false" />
              <Toggle id="tog" isOn="true" />
              <Button id="btn" disabled="">Btn</Button>
            </VStack>
            """,
            into: tabID
        )
        let initialRoot = try #require(host.currentRoot(for: tabID))
        let dg = try #require(findElement(named: "DisclosureGroup", in: initialRoot))
        let tog = try #require(findElement(named: "Toggle", in: initialRoot))
        let btn = try #require(findElement(named: "Button", in: initialRoot))

        host.emitOps(tabID: tabID, ops: [
            .setAttribute(nodeID: dg.id, name: "isExpanded", value: "true"),
            .setAttribute(nodeID: tog.id, name: "isOn", value: "false"),
            .setAttribute(nodeID: btn.id, name: "disabled", value: "false"),
        ])
        await host.requestResync(tabID: tabID)
        guard case let .resetDocument(resynced) = delegate.commits.last?.ops.first else {
            Issue.record("Expected resetDocument on resync")
            return
        }
        let syncedDG = try #require(findElement(named: "DisclosureGroup", in: resynced))
        let syncedTog = try #require(findElement(named: "Toggle", in: resynced))
        let syncedBtn = try #require(findElement(named: "Button", in: resynced))
        #expect(syncedDG.controlState == .checked(true))
        #expect(syncedDG.interactionStates.contains(.checked))
        #expect(syncedTog.controlState == .checked(false))
        #expect(!syncedTog.interactionStates.contains(.checked))
        #expect(!syncedBtn.interactionStates.contains(.disabled))

        // Modal hint preserved across .replace on history traversal, and .popToRoot filtered on reload.
        let urlRoot = try #require(URL(string: "https://fyre.local/root"))
        let urlSheet = try #require(URL(string: "https://fyre.local/sheet"))
        let urlSheet2 = try #require(URL(string: "https://fyre.local/sheet2"))

        _ = host.loadVML("<VStack><Text>Root</Text></VStack>", into: tabID, url: urlRoot, presentationHint: .popToRoot)
        await host.reload(tabID: tabID)
        #expect(delegate.navigations.last?.presentationHint == nil)

        _ = host.loadVML("<VStack><Text>Sheet 1</Text></VStack>", into: tabID, url: urlSheet, presentationHint: .sheet)
        _ = host.loadVML("<VStack><Text>Sheet 2</Text></VStack>", into: tabID, url: urlSheet2, presentationHint: .replace)
        await host.goBack(tabID: tabID)
        await host.goForward(tabID: tabID)
        #expect(delegate.navigations.last?.url == urlSheet2)
        #expect(delegate.navigations.last?.presentationHint == .sheet)
    }

    @Test("Numeric newline entities (&#10;, &#x0A;), UInt64.max startingNodeID wraparound, and mixed-batch advanceNextNodeID (P3-9)")
    func newlineEntityPreservationAndNodeIDWraparound() async throws {
        // 1. Intentional newline character references inside <Text> are preserved while structural indentation is stripped.
        var nextID: FyreNodeID = 1
        let entityDoc = try LocalVMLParser.parse(
            """
            <VStack>
              <Text id="lf">&#10;</Text>
              <Text id="hex">&#x0A;</Text>
            </VStack>
            """,
            startingNodeID: &nextID
        )
        let vstack = try #require(entityDoc.children.first)
        #expect(vstack.children.count == 2)
        #expect(vstack.children[0].children.first?.textValue == "\n")
        #expect(vstack.children[1].children.first?.textValue == "\n")

        // 2. startingNodeID at UInt64.max wraps cleanly to 1 without ever allocating 0.
        var maxCursor: FyreNodeID = UInt64.max
        let wrappedDoc = try LocalVMLParser.parse("<VStack><Text>Hi</Text></VStack>", startingNodeID: &maxCursor)
        var stack = [wrappedDoc]
        var seenIDs: [FyreNodeID] = []
        while let current = stack.popLast() {
            #expect(current.id != 0)
            seenIDs.append(current.id)
            stack.append(contentsOf: current.children)
        }
        #expect(Set(seenIDs).count == seenIDs.count)
        #expect(wrappedDoc.id == UInt64.max)
        #expect(maxCursor >= 1 && maxCursor != 0)

        // 3. Batch containing both UInt64.max and finite ID 500 advances nextNodeID past 500.
        let host = LocalVMLMockHost()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        _ = host.loadVML("<VStack><Text>Init</Text></VStack>", into: tabID)
        let initRoot = try #require(host.currentRoot(for: tabID))
        let initVStack = try #require(findElement(named: "VStack", in: initRoot))

        host.emitOps(tabID: tabID, ops: [
            .insertSubtree(parentID: initVStack.id, previousSiblingID: nil, node: FyreSubtreeNode(id: UInt64.max, kind: .element, tagName: "Max")),
            .insertSubtree(parentID: initVStack.id, previousSiblingID: nil, node: FyreSubtreeNode(id: 500, kind: .element, tagName: "Finite")),
        ])
        let nextCommit = try #require(host.loadVML("<VStack><Text>AfterMixed</Text></VStack>", into: tabID))
        guard case let .resetDocument(afterMixedRoot) = nextCommit.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }
        #expect(afterMixedRoot.id > 500)
    }

    @Test("allocateNodeID / allocateNodeIDs reserve contiguous non-zero IDs from the tab cursor and fail closed after close/shutdown")
    func allocateNodeIDsReservesFromTabCursor() async throws {
        let host = LocalVMLMockHost()
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        _ = host.loadVML("<VStack><Text>Base</Text></VStack>", into: tabID)

        let id1 = try #require(host.allocateNodeID(in: tabID))
        let id2 = try #require(host.allocateNodeID(in: tabID))
        let batchBase = try #require(host.allocateNodeIDs(count: 5, in: tabID))
        let idAfterBatch = try #require(host.allocateNodeID(in: tabID))

        #expect(id1 > 0)
        #expect(id2 == id1 + 1)
        #expect(batchBase == id2 + 1)
        #expect(idAfterBatch == batchBase + 5)
        #expect(host.allocateNodeIDs(count: 0, in: tabID) == nil)
        #expect(host.allocateNodeID(in: 999_999) == nil)

        await host.closeTab(tabID)
        #expect(host.allocateNodeID(in: tabID) == nil)
        await host.shutdown()
        #expect(host.allocateNodeID(in: tabID) == nil)
    }

    @Test("FyreClientProfile.detectedTargetPlatform never blocks on DispatchQueue.main.sync from off-main threads")
    func detectedTargetPlatformIsDeadlockFreeOffMainThread() {
        let sem = DispatchSemaphore(value: 0)
        final class PlatformBox: @unchecked Sendable {
            var value: FyreTargetPlatform?
        }
        let box = PlatformBox()
        DispatchQueue.global(qos: .userInitiated).async {
            box.value = FyreClientProfile.detectedTargetPlatform()
            sem.signal()
        }
        let waitResult = sem.wait(timeout: .now() + .seconds(2))
        #expect(waitResult == .success)
        #expect(box.value != nil)
    }
}

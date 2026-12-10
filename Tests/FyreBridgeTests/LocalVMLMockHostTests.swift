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
}

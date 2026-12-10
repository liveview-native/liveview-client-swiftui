import Foundation
import FyreBridge

/// Top-level preview destinations available in `FyrePreviewApp`.
enum PreviewRoute: String, CaseIterable, Identifiable, Hashable, Sendable {
    case counter = "/counter"
    case forms = "/forms"
    case navigation = "/navigation"
    case benchmark = "/benchmark"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .counter:
            return "Counter"
        case .forms:
            return "Form Controls"
        case .navigation:
            return "Navigation & Sheets"
        case .benchmark:
            return "Live Benchmark"
        }
    }

    var subtitle: String {
        switch self {
        case .counter:
            return "Atomic RenderOp state updates"
        case .forms:
            return "Bidirectional FyreControlState sync"
        case .navigation:
            return "Push stack, snapshots, sheets & dialogs"
        case .benchmark:
            return "200-op RenderCommit burst latency"
        }
    }

    var systemImage: String {
        switch self {
        case .counter:
            return "plus.forwardslash.minus"
        case .forms:
            return "slider.horizontal.3"
        case .navigation:
            return "rectangle.stack"
        case .benchmark:
            return "gauge.with.dots.needle.67percent"
        }
    }

    var url: URL {
        VMLFixtures.previewURL(path: rawValue)
    }
}

/// Strict case-sensitive VML fixtures and DOM mutation helpers for `FyrePreviewApp`.
///
/// Every fixture uses PascalCase SwiftUI VML tags and canonical `style="..."` modifier chains.
enum VMLFixtures {
    static let benchmarkRowCount = 100
    static let benchmarkOpsPerBurst = benchmarkRowCount * 2

    static let detail1Path = "/detail/1"
    static let detail2Path = "/detail/2"
    static let navigationSheetPath = "/navigation/sheet"

    static var detail1URL: URL { previewURL(path: detail1Path) }
    static var detail2URL: URL { previewURL(path: detail2Path) }
    static var navigationSheetURL: URL { previewURL(path: navigationSheetPath) }

    static func previewURL(path: String) -> URL {
        var components = URLComponents()
        components.scheme = "fyre"
        components.host = "preview"
        components.path = path.hasPrefix("/") ? path : "/\(path)"
        return components.url ?? URL(fileURLWithPath: path)
    }

    /// Registers all static preview routes on a shared `LocalVMLMockHost`.
    static func registerAllRoutes(on host: LocalVMLMockHost) {
        host.registerRoute(PreviewRoute.counter.rawValue, vml: counterVML)
        host.registerRoute(PreviewRoute.forms.rawValue, vml: formsVML)
        host.registerRoute(PreviewRoute.navigation.rawValue, vml: navigationRootVML)
        host.registerRoute(detail1Path, vml: detail1VML)
        host.registerRoute(detail2Path, vml: detail2VML)
        host.registerRoute(navigationSheetPath, vml: navigationSheetVML)
        host.registerRoute(PreviewRoute.benchmark.rawValue, vml: benchmarkVML)
    }

    // MARK: - /counter

    static let counterVML: String = """
    <ScrollView>
        <VStack spacing="20" style="padding(24)">
            <VStack spacing="6">
                <Text style="font(.title2).bold()">Counter</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Live RenderOp.setText mutations driven by LocalVMLMockHost</Text>
            </VStack>

            <GroupBox title="Atomic Counter State">
                <VStack spacing="16" style="padding(16)">
                    <Text id="counter-value" style="font(.largeTitle).bold().monospacedDigit()">0</Text>
                    <Text id="counter-status" style="font(.caption).foregroundStyle(.secondary)">Ready - 0 interactions</Text>

                    <HStack spacing="12">
                        <Button id="btn-counter-decrement" style="buttonStyle(.bordered)">
                            <Label systemImage="minus">
                                <Text>Decrement</Text>
                            </Label>
                        </Button>
                        <Button id="btn-counter-increment" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="plus">
                                <Text>Increment</Text>
                            </Label>
                        </Button>
                    </HStack>

                    <HStack spacing="12">
                        <Button id="btn-counter-add-ten" style="buttonStyle(.bordered)">
                            <Text>+10 Step</Text>
                        </Button>
                        <Button id="btn-counter-reset" role="destructive" style="buttonStyle(.borderless)">
                            <Text>Reset</Text>
                        </Button>
                    </HStack>
                </VStack>
            </GroupBox>
        </VStack>
    </ScrollView>
    """

    // MARK: - /forms

    static let formsInitialText = "Fyre SwiftUI"
    static let formsInitialEditorText = "Multi-line VML text editor synced via FyreControlState."
    static let formsInitialDateISO = "2026-12-09T12:00:00Z"
    static let formsInitialColorHex = "#3B82F6"

    static let formsVML: String = """
    <Form>
        <Section>
            <Text template="header">Text Inputs</Text>
            <TextField id="form-textfield" value="\(formsInitialText)" prompt="Enter display name">
                <Text>Display Name</Text>
            </TextField>
            <SecureField id="form-securefield" value="" prompt="Enter passphrase">
                <Text>Passphrase</Text>
            </SecureField>
            <VStack alignment="leading" spacing="6">
                <Text style="font(.caption).foregroundStyle(.secondary)">Notes (TextEditor)</Text>
                <TextEditor id="form-texteditor" value="\(formsInitialEditorText)" style="frame(minHeight: 88)" />
            </VStack>
        </Section>

        <Section>
            <Text template="header">Value &amp; Selection Controls</Text>
            <Toggle id="form-toggle" isOn="true">
                <Text>Live Sync Enabled</Text>
            </Toggle>
            <Slider id="form-slider" value="42" lowerBound="0" upperBound="100" step="1">
                <Text template="label">Opacity</Text>
                <Text template="minimumValueLabel">0</Text>
                <Text template="maximumValueLabel">100</Text>
            </Slider>
            <Stepper id="form-stepper" value="3" lowerBound="0" upperBound="20" step="1">
                <Text id="form-stepper-label">Batch Size: 3</Text>
            </Stepper>
            <Picker id="form-picker" selection="swiftui">
                <Text template="label">Render Target</Text>
                <Group template="content">
                    <Text tag="swiftui">SwiftUI</Text>
                    <Text tag="metal">Metal</Text>
                    <Text tag="canvas">Canvas</Text>
                </Group>
            </Picker>
            <DatePicker id="form-datepicker" selection="\(formsInitialDateISO)" displayedComponents="date">
                <Text>Target Release</Text>
            </DatePicker>
            <ColorPicker id="form-colorpicker" selection="\(formsInitialColorHex)" supportsOpacity="true">
                <Text>Accent Color</Text>
            </ColorPicker>
        </Section>

        <Section>
            <Text template="header">Live Synced Host Values</Text>
            <LabeledContent>
                <Text template="label">TextField</Text>
                <Text id="sync-textfield" template="content" style="font(.caption).monospaced()">\(formsInitialText)</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">SecureField</Text>
                <Text id="sync-securefield" template="content" style="font(.caption).monospaced()">0 chars</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">TextEditor</Text>
                <Text id="sync-texteditor" template="content" style="font(.caption).monospaced()">\(formsInitialEditorText.count) chars</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Toggle</Text>
                <Text id="sync-toggle" template="content" style="font(.caption).monospaced()">true</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Slider</Text>
                <Text id="sync-slider" template="content" style="font(.caption).monospaced()">42</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Stepper</Text>
                <Text id="sync-stepper" template="content" style="font(.caption).monospaced()">3</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Picker</Text>
                <Text id="sync-picker" template="content" style="font(.caption).monospaced()">swiftui</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">DatePicker</Text>
                <Text id="sync-datepicker" template="content" style="font(.caption).monospaced()">\(formsInitialDateISO)</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">ColorPicker</Text>
                <Text id="sync-colorpicker" template="content" style="font(.caption).monospaced()">\(formsInitialColorHex)</Text>
            </LabeledContent>
            <Button id="btn-forms-reset" role="destructive" style="buttonStyle(.bordered)">
                <Text>Reset All Controls</Text>
            </Button>
        </Section>
    </Form>
    """

    // MARK: - /navigation, /detail/1, /detail/2, /navigation/sheet

    static let navigationRootVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
        <List style='navigationTitle("Navigation &amp; Sheets")'>
            <Section>
                <Text template="header">Push Stack &amp; Swipe-Back Snapshots</Text>
                <Button id="btn-nav-detail-1" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="arrow.right.circle">
                        <Text>Push Detail #1 (/detail/1)</Text>
                    </Label>
                </Button>
                <Button id="btn-nav-detail-2" style="buttonStyle(.bordered)">
                    <Label systemImage="arrow.right.circle.fill">
                        <Text>Push Detail #2 (/detail/2)</Text>
                    </Label>
                </Button>
            </Section>

            <Section>
                <Text template="header">Modal Presentation</Text>
                <Button id="btn-nav-sheet" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="rectangle.bottomhalf.inset.filled">
                        <Text>Present Modal Sheet (.sheet)</Text>
                    </Label>
                </Button>
            </Section>

            <Section>
                <Text template="header">Native JS Dialogs</Text>
                <Button id="btn-dialog-alert" style="buttonStyle(.bordered)">
                    <Label systemImage="exclamationmark.bubble">
                        <Text>Trigger alert()</Text>
                    </Label>
                </Button>
                <Button id="btn-dialog-confirm" style="buttonStyle(.bordered)">
                    <Label systemImage="questionmark.circle">
                        <Text>Trigger confirm()</Text>
                    </Label>
                </Button>
                <Button id="btn-dialog-prompt" style="buttonStyle(.bordered)">
                    <Label systemImage="text.cursor">
                        <Text>Trigger prompt()</Text>
                    </Label>
                </Button>
                <Text id="nav-dialog-status" style="font(.caption).foregroundStyle(.secondary)">Last dialog: none</Text>
            </Section>
        </List>
    </NavigationStack>
    """

    static let detail1VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #1">
        <ScrollView style='navigationTitle("Detail #1")'>
            <VStack spacing="16" style="padding(24)">
                <Image systemName="1.circle.fill" style="font(.largeTitle).foregroundStyle(.blue)" />
                <Text style="font(.title).bold()">Detail Screen #1</Text>
                <Text style="font(.body).foregroundStyle(.secondary)">Route /detail/1 pushed onto NavigationCoordinator. Swipe back or tap Back to transition smoothly over the frozen snapshot.</Text>

                <HStack spacing="12">
                    <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="arrow.right.circle">
                            <Text>Push Detail #2</Text>
                        </Label>
                    </Button>
                    <Button id="btn-nav-sheet" style="buttonStyle(.bordered)">
                        <Text>Open Sheet</Text>
                    </Button>
                </HStack>

                <Button id="btn-nav-back" style="buttonStyle(.borderless)">
                    <Text>Go Back to Root</Text>
                </Button>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    static let detail2VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #2">
        <ScrollView style='navigationTitle("Detail #2")'>
            <VStack spacing="16" style="padding(24)">
                <Image systemName="2.circle.fill" style="font(.largeTitle).foregroundStyle(.purple)" />
                <Text style="font(.title).bold()">Detail Screen #2</Text>
                <Text style="font(.body).foregroundStyle(.secondary)">Route /detail/2 at stack depth 2. Pop one level via Back/swipe-back or return directly to root with presentationHint: .popToRoot.</Text>

                <HStack spacing="12">
                    <Button id="btn-nav-back" style="buttonStyle(.bordered)">
                        <Text>Back to Detail #1</Text>
                    </Button>
                    <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent)">
                        <Text>Pop to Root</Text>
                    </Button>
                </HStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    static let navigationSheetVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
        <VStack spacing="16" style='padding(24).navigationTitle("Modal Sheet")'>
            <Image systemName="sparkles" style="font(.largeTitle).foregroundStyle(.blue)" />
            <Text style="font(.title2).bold()">Native Sheet Presentation</Text>
            <Text style="font(.body).foregroundStyle(.secondary)">Loaded with LocalVMLMockHost.loadVML(..., presentationHint: .sheet). Swipe down or tap Dismiss to invoke goBack().</Text>
            <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent)">
                <Text>Dismiss Sheet</Text>
            </Button>
        </VStack>
    </NavigationStack>
    """

    // MARK: - /benchmark

    static let benchmarkVML: String = {
        var rows = ""
        rows.reserveCapacity(benchmarkRowCount * 96)
        for index in 0..<benchmarkRowCount {
            let formattedIndex = String(format: "%02d", index)
            rows += """
                    <Text id="bench-cell-\(index)" style="font(.caption).monospaced()">Row #\(formattedIndex) - idle</Text>
            """
            rows += "\n"
        }

        return """
        <VStack spacing="16" style="padding(20)">
            <VStack spacing="4">
                <Text style="font(.title2).bold()">Live Burst Benchmark</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Emits atomic 200-op RenderCommit bursts timed with os.OSSignposter (dev.fyre.preview / benchmark)</Text>
            </VStack>

            <GroupBox title="Commit-to-Apply Latency HUD">
                <HStack spacing="24" style="padding(12)">
                    <VStack spacing="2">
                        <Text style="font(.caption).foregroundStyle(.secondary)">Last</Text>
                        <Text id="bench-hud-last" style="font(.title3).bold().monospacedDigit()">-- ms</Text>
                    </VStack>
                    <VStack spacing="2">
                        <Text style="font(.caption).foregroundStyle(.secondary)">p50</Text>
                        <Text id="bench-hud-p50" style="font(.title3).bold().monospacedDigit()">-- ms</Text>
                    </VStack>
                    <VStack spacing="2">
                        <Text style="font(.caption).foregroundStyle(.secondary)">p95</Text>
                        <Text id="bench-hud-p95" style="font(.title3).bold().monospacedDigit()">-- ms</Text>
                    </VStack>
                    <VStack spacing="2">
                        <Text style="font(.caption).foregroundStyle(.secondary)">Bursts</Text>
                        <Text id="bench-hud-runs" style="font(.title3).bold().monospacedDigit()">0</Text>
                    </VStack>
                </HStack>
            </GroupBox>

            <HStack spacing="12">
                <Button id="btn-benchmark-burst" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="bolt.fill">
                        <Text>Run 200-Op Burst</Text>
                    </Label>
                </Button>
                <Button id="btn-benchmark-series" style="buttonStyle(.bordered)">
                    <Text>Run 10x Series</Text>
                </Button>
                <Button id="btn-benchmark-reset" role="destructive" style="buttonStyle(.borderless)">
                    <Text>Reset</Text>
                </Button>
            </HStack>

            <Divider />

            <ScrollView>
                <LazyVStack alignment="leading" spacing="4">
        \(rows)        </LazyVStack>
            </ScrollView>
        </VStack>
        """
    }()

    // MARK: - Subtree Lookup & Mutation Builders

    /// Finds a node in `root` by its engine-assigned `FyreNodeID`.
    static func findNode(withID targetID: FyreNodeID, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        if root.id == targetID {
            return root
        }
        for child in root.children {
            if let match = findNode(withID: targetID, in: child) {
                return match
            }
        }
        return nil
    }

    /// Finds an element node in `root` by its exact case-sensitive `id` attribute.
    static func findElement(withElementID elementID: String, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
        if root.kind == .element && root.attributes["id"] == elementID {
            return root
        }
        for child in root.children {
            if let match = findElement(withElementID: elementID, in: child) {
                return match
            }
        }
        return nil
    }

    /// Indexes all element nodes with an `id` attribute in a single O(N) pass.
    static func indexElementsByID(in root: FyreSubtreeNode) -> [String: FyreSubtreeNode] {
        var index: [String: FyreSubtreeNode] = [:]
        collectElementsByID(root, into: &index)
        return index
    }

    private static func collectElementsByID(
        _ node: FyreSubtreeNode,
        into index: inout [String: FyreSubtreeNode]
    ) {
        if node.kind == .element, let elementID = node.attributes["id"] {
            index[elementID] = node
        }
        for child in node.children {
            collectElementsByID(child, into: &index)
        }
    }

    /// Builds a `RenderOp` updating the textual display of the element identified by `elementID`.
    ///
    /// Prefers `.setText` on the element's `.text` child node when present, falling back to
    /// `.setAttribute(name: "content", ...)` if the element has no `.text` child.
    static func textUpdateOp(
        elementID: String,
        text: String,
        in root: FyreSubtreeNode
    ) -> RenderOp? {
        guard let element = findElement(withElementID: elementID, in: root) else {
            return nil
        }
        return textUpdateOp(for: element, text: text)
    }

    static func textUpdateOp(for element: FyreSubtreeNode, text: String) -> RenderOp {
        if let textChild = element.children.first(where: { $0.kind == .text }) {
            return .setText(nodeID: textChild.id, text: text)
        }
        return .setAttribute(nodeID: element.id, name: "content", value: text)
    }

    /// Builds an exact 200-op `RenderOp` burst mutating all 100 benchmark cells (`.setText` + `.setAttribute`).
    static func buildBenchmarkBurstOps(
        burstIndex: Int,
        in root: FyreSubtreeNode
    ) -> [RenderOp] {
        let indexed = indexElementsByID(in: root)
        var ops: [RenderOp] = []
        ops.reserveCapacity(benchmarkOpsPerBurst)

        for row in 0..<benchmarkRowCount {
            guard let element = indexed["bench-cell-\(row)"] else {
                continue
            }
            let formattedRow = String(format: "%02d", row)
            let token = (burstIndex &* 31 &+ row) % 1000
            let formattedToken = String(format: "%03d", token)
            ops.append(textUpdateOp(for: element, text: "Row #\(formattedRow) - burst #\(burstIndex) - val \(formattedToken)"))
            ops.append(.setAttribute(nodeID: element.id, name: "data-burst", value: "\(burstIndex)"))
        }

        return ops
    }

    /// Computes nearest-rank percentile `p` in `[0, 1]` over latency samples.
    static func percentile(_ p: Double, in samples: [Double]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let clamped = min(max(p, 0.0), 1.0)
        let rawIndex = Int(ceil(clamped * Double(sorted.count))) - 1
        let index = min(max(rawIndex, 0), sorted.count - 1)
        return sorted[index]
    }
}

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

    /// Returns the raw VML source for a given preview URL or fallback route (for the VML inspector).
    static func vmlSource(for url: URL?, fallback route: PreviewRoute) -> String {
        switch url?.path ?? route.rawValue {
        case PreviewRoute.counter.rawValue:
            return counterVML
        case PreviewRoute.forms.rawValue:
            return formsVML
        case PreviewRoute.navigation.rawValue:
            return navigationRootVML
        case detail1Path:
            return detail1VML
        case detail2Path:
            return detail2VML
        case navigationSheetPath:
            return navigationSheetVML
        case PreviewRoute.benchmark.rawValue:
            return benchmarkVML
        default:
            return counterVML
        }
    }

    // MARK: - /counter

    static let counterVML: String = """
    <ScrollView>
        <VStack spacing="24" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title).bold()">Counter</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Each tap sends a trusted activate event to LocalVMLMockHost and applies an atomic RenderOp.setText diff back to the live node.</Text>
            </VStack>

            <VStack spacing="22" style="padding(32).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <VStack spacing="6">
                    <Text id="counter-value" style="font(Font.system(size: 64, weight: .semibold, design: .rounded)).monospacedDigit()">0</Text>
                    <Text id="counter-status" style="font(.callout).foregroundStyle(.secondary)">Ready - 0 interactions</Text>
                </VStack>

                <HStack spacing="12">
                    <Button id="btn-counter-decrement" style="buttonStyle(.bordered).controlSize(.large)">
                        <Label systemImage="minus">
                            <Text>Decrement</Text>
                        </Label>
                    </Button>
                    <Button id="btn-counter-increment" style="buttonStyle(.borderedProminent).controlSize(.large)">
                        <Label systemImage="plus">
                            <Text>Increment</Text>
                        </Label>
                    </Button>
                </HStack>

                <Divider />

                <HStack spacing="16">
                    <Button id="btn-counter-add-ten" style="buttonStyle(.bordered)">
                        <Label systemImage="forward.fill">
                            <Text>Add 10</Text>
                        </Label>
                    </Button>
                    <Spacer />
                    <Button id="btn-counter-reset" role="destructive" style="buttonStyle(.borderless)">
                        <Label systemImage="arrow.counterclockwise">
                            <Text>Reset</Text>
                        </Label>
                    </Button>
                </HStack>
            </VStack>

            <HStack spacing="12" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                <Image systemName="bolt.horizontal.circle.fill" style="font(.title3).foregroundStyle(.blue)" />
                <VStack alignment="leading" spacing="2">
                    <Text style="font(.subheadline).bold()">Single-node diffing</Text>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Only the two changed text nodes update per tap; the surrounding view hierarchy stays untouched.</Text>
                </VStack>
            </HStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - /forms

    static let formsInitialText = "Fyre SwiftUI"
    static let formsInitialEditorText = "Multi-line VML text editor synced via FyreControlState."
    static let formsInitialDateISO = "2026-12-09T12:00:00Z"
    static let formsInitialColorHex = "#3B82F6"

    static let formsVML: String = """
    <Form style="formStyle(.grouped)">
        <Section>
            <Text template="header">Text Inputs</Text>
            <TextField id="form-textfield" value="\(formsInitialText)" prompt="Enter display name">
                <Text>Display Name</Text>
            </TextField>
            <SecureField id="form-securefield" value="" prompt="Enter passphrase">
                <Text>Passphrase</Text>
            </SecureField>
            <VStack alignment="leading" spacing="6" style="padding(.vertical, 4)">
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Notes</Text>
                <TextEditor id="form-texteditor" value="\(formsInitialEditorText)" style="frame(minHeight: 84).padding(6).scrollContentBackground(.hidden).background(.quinary, in: .rect(cornerRadius: 8, style: .continuous))" />
            </VStack>
        </Section>

        <Section>
            <Text template="header">Preferences &amp; Controls</Text>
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
            <Text template="header">Host State Mirror</Text>
            <LabeledContent>
                <Text template="label">Display Name</Text>
                <Text id="sync-textfield" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">\(formsInitialText)</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Passphrase</Text>
                <Text id="sync-securefield" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">0 chars</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Notes</Text>
                <Text id="sync-texteditor" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">\(formsInitialEditorText.count) chars</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Live Sync</Text>
                <Text id="sync-toggle" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">true</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Opacity</Text>
                <Text id="sync-slider" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">42</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Batch Size</Text>
                <Text id="sync-stepper" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">3</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Render Target</Text>
                <Text id="sync-picker" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">swiftui</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Target Release</Text>
                <Text id="sync-datepicker" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">\(formsInitialDateISO)</Text>
            </LabeledContent>
            <LabeledContent>
                <Text template="label">Accent Color</Text>
                <Text id="sync-colorpicker" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">\(formsInitialColorHex)</Text>
            </LabeledContent>
        </Section>

        <Section>
            <HStack>
                <Spacer />
                <Button id="btn-forms-reset" role="destructive" style="buttonStyle(.bordered)">
                    <Label systemImage="arrow.counterclockwise">
                        <Text>Reset All Controls</Text>
                    </Label>
                </Button>
            </HStack>
        </Section>
    </Form>
    """

    // MARK: - /navigation, /detail/1, /detail/2, /navigation/sheet

    static let navigationRootVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
        <Form style="formStyle(.grouped)">
            <Section>
                <Text template="header">Push Stack &amp; Swipe-Back Snapshots</Text>
                <Button id="btn-nav-detail-1" style="buttonStyle(.plain)">
                    <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                        <Image systemName="1.circle.fill" style="font(.title2).foregroundStyle(.blue)" />
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.body)">Detail Screen #1</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Push /detail/1 onto NavigationCoordinator with frozen root snapshot</Text>
                        </VStack>
                        <Spacer />
                        <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                    </HStack>
                </Button>
                <Button id="btn-nav-detail-2" style="buttonStyle(.plain)">
                    <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                        <Image systemName="2.circle.fill" style="font(.title2).foregroundStyle(.indigo)" />
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.body)">Detail Screen #2</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Jump directly to /detail/2 and test popToRoot</Text>
                        </VStack>
                        <Spacer />
                        <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                    </HStack>
                </Button>
            </Section>

            <Section>
                <Text template="header">Modal Presentation</Text>
                <Button id="btn-nav-sheet" style="buttonStyle(.plain)">
                    <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                        <Image systemName="rectangle.bottomhalf.inset.filled" style="font(.title2).foregroundStyle(.teal)" />
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.body)">Present Native Sheet</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Loads /navigation/sheet with presentationHint: .sheet</Text>
                        </VStack>
                        <Spacer />
                        <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                    </HStack>
                </Button>
            </Section>

            <Section>
                <Text template="header">Native Dialog Bridge</Text>
                <HStack spacing="10" style="padding(.vertical, 4)">
                    <Button id="btn-dialog-alert" style="buttonStyle(.bordered)">
                        <Label systemImage="exclamationmark.bubble">
                            <Text>alert()</Text>
                        </Label>
                    </Button>
                    <Button id="btn-dialog-confirm" style="buttonStyle(.bordered)">
                        <Label systemImage="questionmark.circle">
                            <Text>confirm()</Text>
                        </Label>
                    </Button>
                    <Button id="btn-dialog-prompt" style="buttonStyle(.bordered)">
                        <Label systemImage="text.cursor">
                            <Text>prompt()</Text>
                        </Label>
                    </Button>
                </HStack>
                <LabeledContent>
                    <Text template="label">Last Response</Text>
                    <Text id="nav-dialog-status" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">none</Text>
                </LabeledContent>
            </Section>
        </Form>
    </NavigationStack>
    """

    static let detail1VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #1">
        <ScrollView style='navigationTitle("Detail #1")'>
            <VStack spacing="20" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                <VStack spacing="12" style="padding(28).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <Image systemName="1.circle.fill" style="font(Font.system(size: 40)).foregroundStyle(.blue)" />
                    <Text style="font(.title2).bold()">Detail Screen #1</Text>
                    <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/1 pushed onto NavigationCoordinator. Use Back or swipe-back to animate smoothly over the frozen snapshot.</Text>

                    <HStack spacing="12" style="padding(.top, 8)">
                        <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent).controlSize(.large)">
                            <Label systemImage="arrow.right.circle">
                                <Text>Push Detail #2</Text>
                            </Label>
                        </Button>
                        <Button id="btn-nav-sheet" style="buttonStyle(.bordered).controlSize(.large)">
                            <Text>Open Sheet</Text>
                        </Button>
                    </HStack>

                    <Button id="btn-nav-back" style="buttonStyle(.borderless).padding(.top, 4)">
                        <Text>Back to Root</Text>
                    </Button>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    static let detail2VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #2">
        <ScrollView style='navigationTitle("Detail #2")'>
            <VStack spacing="20" style="padding(32).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                <VStack spacing="12" style="padding(28).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <Image systemName="2.circle.fill" style="font(Font.system(size: 40)).foregroundStyle(.indigo)" />
                    <Text style="font(.title2).bold()">Detail Screen #2</Text>
                    <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/2 at stack depth 2. Pop one level with Back, or clear the entire stack using presentationHint: .popToRoot.</Text>

                    <HStack spacing="12" style="padding(.top, 8)">
                        <Button id="btn-nav-back" style="buttonStyle(.bordered).controlSize(.large)">
                            <Text>Back to Detail #1</Text>
                        </Button>
                        <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent).controlSize(.large)">
                            <Text>Pop to Root</Text>
                        </Button>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    static let navigationSheetVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
        <VStack spacing="16" style='padding(32).frame(minWidth: 380).navigationTitle("Modal Sheet")'>
            <Image systemName="rectangle.bottomhalf.inset.filled" style="font(Font.system(size: 36)).foregroundStyle(.teal)" />
            <Text style="font(.title2).bold()">Native Sheet Presentation</Text>
            <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Presented via presentationHint: .sheet on LocalVMLMockHost. Dismissing invokes session.goBack() cleanly.</Text>
            <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)">
                <Text>Dismiss</Text>
            </Button>
        </VStack>
    </NavigationStack>
    """

    // MARK: - /benchmark

    static let benchmarkVML: String = {
        var rows = ""
        rows.reserveCapacity(benchmarkRowCount * 220)
        for index in 0..<benchmarkRowCount {
            let formattedIndex = String(format: "%02d", index)
            rows += """
                        <HStack spacing="12" style="padding(.horizontal, 14).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary).frame(width: 32, alignment: .leading)">#\(formattedIndex)</Text>
                            <Text id="bench-cell-\(index)" style="font(.callout).monospaced()">idle</Text>
                            <Spacer />
                        </HStack>
            """
            if index < benchmarkRowCount - 1 {
                rows += "\n                        <Divider />\n"
            } else {
                rows += "\n"
            }
        }

        return """
        <VStack alignment="leading" spacing="18" style="padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)">
            <HStack alignment="center" spacing="12" style="frame(maxWidth: .infinity)">
                <VStack alignment="leading" spacing="4">
                    <Text style="font(.title).bold()">Live Burst Benchmark</Text>
                    <Text style="font(.subheadline).foregroundStyle(.secondary)">200 atomic RenderOps per burst (100 text + 100 attribute diffs) timed with OSSignposter</Text>
                </VStack>
                <Spacer />
                <HStack spacing="10">
                    <Button id="btn-benchmark-burst" style="buttonStyle(.borderedProminent).controlSize(.large)">
                        <Label systemImage="bolt.fill">
                            <Text>Run Burst</Text>
                        </Label>
                    </Button>
                    <Button id="btn-benchmark-series" style="buttonStyle(.bordered).controlSize(.large)">
                        <Text>Run 10x</Text>
                    </Button>
                    <Button id="btn-benchmark-reset" role="destructive" style="buttonStyle(.borderless)">
                        <Text>Reset</Text>
                    </Button>
                </HStack>
            </HStack>

            <HStack spacing="12" style="frame(maxWidth: .infinity)">
                <VStack alignment="leading" spacing="4" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Last Burst</Text>
                    <Text id="bench-hud-last" style="font(.title2).bold().monospacedDigit()">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary)">p50 (budget &lt; 4 ms)</Text>
                    <Text id="bench-hud-p50" style="font(.title2).bold().monospacedDigit()">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary)">p95 (budget &lt; 8 ms)</Text>
                    <Text id="bench-hud-p95" style="font(.title2).bold().monospacedDigit()">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Bursts Run</Text>
                    <Text id="bench-hud-runs" style="font(.title2).bold().monospacedDigit()">0</Text>
                </VStack>
            </HStack>

            <ScrollView style="background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                <LazyVStack alignment="leading" spacing="0">
        \(rows)                </LazyVStack>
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
            let token = (burstIndex &* 31 &+ row) % 1000
            let formattedToken = String(format: "%03d", token)
            ops.append(textUpdateOp(for: element, text: "burst #\(burstIndex)   val \(formattedToken)"))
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

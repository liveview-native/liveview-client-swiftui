import Foundation

extension ShowcaseFixtures {
    // MARK: - /navigation, /detail/1, /detail/2, /navigation/sheet

    public static let navigationRootVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
        <Form style='formStyle(.grouped).navigationTitle("Navigation &amp; Sheets")'>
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
                <Text template="header">Declarative NavigationLink</Text>
                <NavigationLink id="nav-link-url" destination="/detail/1" style="buttonStyle(.plain)">
                    <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                        <Image systemName="link.circle.fill" style="font(.title2).foregroundStyle(.cyan)" />
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.body)">URL NavigationLink (/detail/1)</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Declarative destination="/detail/1" calls session.navigate(to:) directly</Text>
                        </VStack>
                        <Spacer />
                        <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                    </HStack>
                </NavigationLink>
                <NavigationLink id="nav-link-inline">
                    <HStack spacing="12" template="label" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading)">
                        <Image systemName="sparkles.rectangle.stack.fill" style="font(.title2).foregroundStyle(.purple)" />
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.body)">Inline Client Destination</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Pushes template="destination" locally without a host round-trip</Text>
                        </VStack>
                    </HStack>
                    <ScrollView template="destination" style='navigationTitle("Inline Destination")'>
                        <VStack spacing="20" style="padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                            <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                                <Image systemName="sparkles.rectangle.stack.fill" style="font(Font.system(size: 38)).foregroundStyle(.purple)" />
                                <Text style="font(.title2).bold()">Client-Only Destination</Text>
                                <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Rendered directly from &lt;NavigationLink&gt; children using template="destination". The full FyreTabSession environment stays attached across the push boundary.</Text>
                            </VStack>
                        </VStack>
                    </ScrollView>
                </NavigationLink>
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
                <HStack spacing="8" style="padding(.vertical, 4)">
                    <Button id="btn-dialog-alert" style="buttonStyle(.bordered)">
                        <Label systemImage="exclamationmark.bubble">
                            <Text style="lineLimit(1).minimumScaleFactor(0.8)">alert()</Text>
                        </Label>
                    </Button>
                    <Button id="btn-dialog-confirm" style="buttonStyle(.bordered)">
                        <Label systemImage="questionmark.circle">
                            <Text style="lineLimit(1).minimumScaleFactor(0.8)">confirm()</Text>
                        </Label>
                    </Button>
                    <Button id="btn-dialog-prompt" style="buttonStyle(.bordered)">
                        <Label systemImage="text.cursor">
                            <Text style="lineLimit(1).minimumScaleFactor(0.8)">prompt()</Text>
                        </Label>
                    </Button>
                </HStack>
                <LabeledContent>
                    <Text template="label">Last Response</Text>
                    <Text id="nav-dialog-status" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">none</Text>
                </LabeledContent>
            </Section>

            <Section>
                <Text template="header">Embedded TabView</Text>
                <TabView id="nav-inline-tabview" selection="overview" style="frame(height: 150)">
                    <Tab title="Overview" systemImage="star" value="overview">
                        <VStack spacing="6" style="padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)">
                            <Text style="font(.headline)">Overview Tab</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Selection syncs bidirectionally via FyreControlState.selection.</Text>
                        </VStack>
                    </Tab>
                    <Tab title="History" systemImage="clock" value="history">
                        <VStack spacing="6" style="padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)">
                            <Text style="font(.headline)">History Stack</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Frozen snapshots preserve outgoing views during swipe-back.</Text>
                        </VStack>
                    </Tab>
                    <Tab title="Settings" systemImage="gearshape" value="settings">
                        <VStack spacing="6" style="padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)">
                            <Text style="font(.headline)">Tab Settings</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Embedded TabView composes cleanly inside Form and NavigationStack.</Text>
                        </VStack>
                    </Tab>
                </TabView>
            </Section>
        </Form>
    </NavigationStack>
    """

    public static let detail1VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #1">
        <ScrollView style='navigationTitle("Detail #1")'>
            <VStack spacing="20" style="padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <Image systemName="1.circle.fill" style="font(Font.system(size: 40)).foregroundStyle(.blue)" />
                    <Text style="font(.title2).bold()">Detail Screen #1</Text>
                    <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/1 pushed onto NavigationCoordinator. Use Back or swipe-back to animate smoothly over the frozen snapshot.</Text>

                    <HStack spacing="12" style="padding(.top, 8)">
                        <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent).controlSize(.large)">
                            <Label systemImage="arrow.right.circle">
                                <Text style="lineLimit(1).minimumScaleFactor(0.85)">Push Detail #2</Text>
                            </Label>
                        </Button>
                        <Button id="btn-nav-sheet" style="buttonStyle(.bordered).controlSize(.large)">
                            <Text style="lineLimit(1).minimumScaleFactor(0.85)">Open Sheet</Text>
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

    public static let detail2VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #2">
        <ScrollView style='navigationTitle("Detail #2")'>
            <VStack spacing="20" style="padding(20).frame(maxWidth: 560).frame(maxWidth: .infinity)">
                <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <Image systemName="2.circle.fill" style="font(Font.system(size: 40)).foregroundStyle(.indigo)" />
                    <Text style="font(.title2).bold()">Detail Screen #2</Text>
                    <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/2 at stack depth 2. Pop one level with Back, or clear the entire stack using presentationHint: .popToRoot.</Text>

                    <HStack spacing="12" style="padding(.top, 8)">
                        <Button id="btn-nav-back" style="buttonStyle(.bordered).controlSize(.large)">
                            <Text style="lineLimit(1).minimumScaleFactor(0.85)">Back to Detail #1</Text>
                        </Button>
                        <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent).controlSize(.large)">
                            <Text style="lineLimit(1).minimumScaleFactor(0.85)">Pop to Root</Text>
                        </Button>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let navigationSheetVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
        <VStack spacing="16" style='padding(28).frame(minWidth: 300, idealWidth: 420, maxWidth: 480).navigationTitle("Modal Sheet")'>
            <Image systemName="rectangle.bottomhalf.inset.filled" style="font(Font.system(size: 36)).foregroundStyle(.teal)" />
            <Text style="font(.title2).bold()">Native Sheet Presentation</Text>
            <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Presented via presentationHint: .sheet on LocalVMLMockHost. Dismissing invokes session.goBack() cleanly.</Text>
            <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)">
                <Text>Dismiss</Text>
            </Button>
        </VStack>
    </NavigationStack>
    """

    // MARK: - /resiliency (Resiliency & Diagnostics Lab)

    public static let resiliencyLabCleanVML: String = resiliencyLabVML(scenario: "clean")

    /// Builds the interactive Resiliency & Diagnostics Lab document with an active sandbox scenario.
    ///
    /// Supported scenarios: `"clean"`, `"lowercase"`, `"unknown"`, `"bad-mods"`, `"nan"`, `"throw"`.
    public static func resiliencyLabVML(scenario: String) -> String {
        let normalizedScenario: String
        let badgeLabel: String
        let badgeColor: String
        let sandboxBody: String

        switch scenario {
        case "lowercase":
            normalizedScenario = "lowercase"
            badgeLabel = "FYRE-TAG-002"
            badgeColor = ".orange"
            sandboxBody = """
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;vstack spacing="8"&gt;...&lt;/vstack&gt;</Text>
                        <vstack spacing="8">
                            <HStack spacing="10" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="textformat.abc" style="font(.title3).foregroundStyle(.orange)" />
                                <VStack alignment="leading" spacing="2">
                                    <Text style="font(.subheadline).bold()">Recovered Child Inside &lt;vstack&gt;</Text>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Lowercase tag emitted FYRE-TAG-002 ("Did you mean &lt;VStack&gt;?") and safely rendered its children.</Text>
                                </VStack>
                            </HStack>
                        </vstack>
            """

        case "unknown":
            normalizedScenario = "unknown"
            badgeLabel = "FYRE-TAG-001"
            badgeColor = ".orange"
            sandboxBody = """
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;MagicCarousel autoplay="true"&gt;...&lt;/MagicCarousel&gt;</Text>
                        <MagicCarousel autoplay="true">
                            <HStack spacing="10" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="sparkles" style="font(.title3).foregroundStyle(.orange)" />
                                <VStack alignment="leading" spacing="2">
                                    <Text style="font(.subheadline).bold()">Fallback Child Inside &lt;MagicCarousel&gt;</Text>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Unregistered tag emitted FYRE-TAG-001 and degraded to rendering its children without crashing.</Text>
                                </VStack>
                            </HStack>
                        </MagicCarousel>
            """

        case "bad-mods":
            normalizedScenario = "bad-mods"
            badgeLabel = "FYRE-MOD-001 + 002"
            badgeColor = ".purple"
            sandboxBody = """
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected style: fakeMod(1).opacity(bad: true).bold()</Text>
                        <VStack alignment="leading" spacing="6" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                            <Text id="lab-bad-mods-text" style="fakeMod(1).opacity(bad: true).bold()">Bold text survived fakeMod(1) and opacity(bad: true)!</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Unknown modifier fakeMod(1) emitted FYRE-MOD-001, bad argument opacity(bad: true) emitted FYRE-MOD-002, and valid .bold() still applied.</Text>
                        </VStack>
            """

        case "nan":
            normalizedScenario = "nan"
            badgeLabel = "FYRE-ATTR-001"
            badgeColor = ".indigo"
            sandboxBody = """
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;Slider value="NaN" lowerBound="100" upperBound="0"&gt;</Text>
                        <VStack alignment="leading" spacing="12" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                            <Slider id="lab-nan-slider" value="NaN" lowerBound="100" upperBound="0">
                                <Text template="label">Sanitized Slider</Text>
                                <Text template="minimumValueLabel">0</Text>
                                <Text template="maximumValueLabel">100</Text>
                            </Slider>
                            <Gauge id="lab-nan-gauge" value="NaN" lowerBound="100" upperBound="0">
                                <Text template="label">Sanitized Gauge (NaN in 100...0)</Text>
                            </Gauge>
                            <Text style="font(.caption).foregroundStyle(.secondary)">NaN values and inverted bounds (100...0) normalized cleanly to safe finite ranges with zero traps.</Text>
                        </VStack>
            """

        case "throw":
            normalizedScenario = "throw"
            badgeLabel = "FYRE-VIEW-001"
            badgeColor = ".red"
            sandboxBody = """
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;SimulatedCrashView&gt; + healthy sibling</Text>
                        <SimulatedCrashView id="lab-simulated-crash">
                            <HStack spacing="10" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="checkmark.shield.fill" style="font(.title3).foregroundStyle(.green)" />
                                <VStack alignment="leading" spacing="2">
                                    <Text style="font(.subheadline).bold()">Recovered Child Inside &lt;SimulatedCrashView&gt;</Text>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">The throwing view builder emitted FYRE-VIEW-001 and fell back to rendering its children.</Text>
                                </VStack>
                            </HStack>
                        </SimulatedCrashView>
                        <HStack spacing="10" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="hand.tap.fill" style="font(.title3).foregroundStyle(.blue)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Healthy Sibling View</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">Sibling views and every fault button above remain completely live and interactive.</Text>
                            </VStack>
                        </HStack>
            """

        default:
            normalizedScenario = "clean"
            badgeLabel = "Clean Baseline"
            badgeColor = ".green"
            sandboxBody = """
                        <HStack spacing="10" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="checkmark.seal.fill" style="font(.title3).foregroundStyle(.green)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Zero Diagnostics Active</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">Tap any fault injector above to render adversarial VML inside this sandbox and observe FyreDiagnostics live.</Text>
                            </VStack>
                        </HStack>
            """
        }

        return """
        <ScrollView>
            <VStack alignment="leading" spacing="20" style="padding(20).frame(maxWidth: 680).frame(maxWidth: .infinity)">
                <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack spacing="10">
                        <Image systemName="shield.checkered" style="font(.title2).foregroundStyle(.red)" />
                        <Text style="font(.title).bold()">Resiliency &amp; Diagnostics</Text>
                    </HStack>
                    <Text style="font(.subheadline).foregroundStyle(.secondary)">Browser-grade fault isolation powered by FyreDiagnostics. Trigger each failure mode live to verify graceful degradation without crashing the app or losing surrounding controls.</Text>
                </VStack>

                <VStack alignment="leading" spacing="12" style="padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <HStack alignment="center" spacing="8" style="frame(maxWidth: .infinity)">
                        <Text style="font(.headline)">Fault Injection Controls</Text>
                        <Spacer />
                        <Button id="btn-lab-reset" style="buttonStyle(.bordered).controlSize(.small)">
                            <Label systemImage="arrow.counterclockwise">
                                <Text style="lineLimit(1)">Reset</Text>
                            </Label>
                        </Button>
                    </HStack>

                    <Divider />

                    <Button id="btn-lab-lowercase" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="textformat.abc" style="font(.title3).foregroundStyle(.orange)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Inject Lowercase Tag</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">&lt;vstack&gt; triggers FYRE-TAG-002 ("Did you mean &lt;VStack&gt;?")</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.14), in: .capsule)">Inject</Text>
                        </HStack>
                    </Button>

                    <Divider />

                    <Button id="btn-lab-unknown" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="questionmark.square.dashed" style="font(.title3).foregroundStyle(.orange)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Inject Unknown Tag</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">&lt;MagicCarousel&gt; triggers FYRE-TAG-001 and falls back to children</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.14), in: .capsule)">Inject</Text>
                        </HStack>
                    </Button>

                    <Divider />

                    <Button id="btn-lab-bad-mods" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="wand.and.stars.inverse" style="font(.title3).foregroundStyle(.purple)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Inject Bad Modifiers</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">fakeMod(1).opacity(bad: true).bold() triggers FYRE-MOD-001 + 002 while .bold() still applies</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 4).background(.purple.opacity(0.14), in: .capsule)">Inject</Text>
                        </HStack>
                    </Button>

                    <Divider />

                    <Button id="btn-lab-nan" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="slider.horizontal.below.rectangle" style="font(.title3).foregroundStyle(.indigo)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Inject NaN &amp; Inverted Ranges</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">&lt;Slider value="NaN" lowerBound="100" upperBound="0"&gt; triggers FYRE-ATTR-001 with zero crash</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.indigo).padding(.horizontal, 10).padding(.vertical, 4).background(.indigo.opacity(0.14), in: .capsule)">Inject</Text>
                        </HStack>
                    </Button>

                    <Divider />

                    <Button id="btn-lab-throw" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="exclamationmark.octagon.fill" style="font(.title3).foregroundStyle(.red)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Inject Throwing View</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">&lt;SimulatedCrashView&gt; triggers FYRE-VIEW-001 and falls back to children while siblings stay live</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.red).padding(.horizontal, 10).padding(.vertical, 4).background(.red.opacity(0.14), in: .capsule)">Inject</Text>
                        </HStack>
                    </Button>

                    <Divider />

                    <Button id="btn-lab-missing-route" style="buttonStyle(.plain)">
                        <HStack spacing="12" style="padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)">
                            <Image systemName="network.slash" style="font(.title3).foregroundStyle(.pink)" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.subheadline).bold()">Trigger 404 Navigation</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary)">Navigates to /missing-404 for FYRE-NAV-003 + non-blocking top error banner with Retry &amp; Dismiss</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(.pink).padding(.horizontal, 10).padding(.vertical, 4).background(.pink.opacity(0.14), in: .capsule)">Trigger</Text>
                        </HStack>
                    </Button>
                </VStack>

                <VStack id="lab-sandbox-card" alignment="leading" spacing="12" style="padding(18).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                    <HStack alignment="center" spacing="8" style="frame(maxWidth: .infinity)">
                        <VStack alignment="leading" spacing="2">
                            <Text style="font(.headline)">Live Sandbox Output</Text>
                            <Text id="lab-sandbox-scenario" style="font(.caption).monospaced().foregroundStyle(.secondary)">scenario: \(normalizedScenario)</Text>
                        </VStack>
                        <Spacer />
                        <Text style="font(.caption).bold().foregroundStyle(\(badgeColor)).padding(.horizontal, 10).padding(.vertical, 4).background(\(badgeColor).opacity(0.14), in: .capsule)">\(badgeLabel)</Text>
                    </HStack>

                    <Divider />

        \(sandboxBody)
                </VStack>
            </VStack>
        </ScrollView>
        """
    }

    // MARK: - /benchmark

    public static let benchmarkVML: String = {
        var rows = ""
        rows.reserveCapacity(benchmarkRowCount * 240)
        for index in 0..<benchmarkRowCount {
            let formattedIndex = String(format: "%02d", index)
            rows += """
                        <HStack spacing="12" style="padding(.horizontal, 14).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary).frame(width: 32, alignment: .leading)">#\(formattedIndex)</Text>
                            <Text id="bench-cell-\(index)" style="font(.callout).monospaced().lineLimit(1).minimumScaleFactor(0.85)">idle</Text>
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
        <VStack alignment="leading" spacing="14" style="padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="4" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.title2).bold()">Live Burst Benchmark</Text>
                    <Text style="font(.subheadline).foregroundStyle(.secondary)">200 atomic RenderOps per burst (100 text + 100 attribute diffs) timed with OSSignposter</Text>
                </VStack>

                <HStack spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Button id="btn-benchmark-burst" style="buttonStyle(.borderedProminent).controlSize(.regular)">
                        <Label systemImage="bolt.fill">
                            <Text style="lineLimit(1)">Run Burst</Text>
                        </Label>
                    </Button>
                    <Button id="btn-benchmark-series" style="buttonStyle(.bordered).controlSize(.regular)">
                        <Text style="lineLimit(1)">Run 10x</Text>
                    </Button>
                    <Spacer />
                    <Button id="btn-benchmark-reset" role="destructive" style="buttonStyle(.borderless)">
                        <Text style="lineLimit(1)">Reset</Text>
                    </Button>
                </HStack>
            </VStack>

            <LazyVGrid columns="adaptive(150)" spacing="10" style="frame(maxWidth: .infinity)">
                <VStack alignment="leading" spacing="4" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">Last Burst</Text>
                    <Text id="bench-hud-last" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">p50 (budget &lt; 4 ms)</Text>
                    <Text id="bench-hud-p50" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">p95 (budget &lt; 8 ms)</Text>
                    <Text id="bench-hud-p95" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                </VStack>
                <VStack alignment="leading" spacing="4" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">Bursts Run</Text>
                    <Text id="bench-hud-runs" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">0</Text>
                </VStack>
            </LazyVGrid>

            <ScrollView style="background(.background, in: .rect(cornerRadius: 12, style: .continuous))">
                <LazyVStack alignment="leading" spacing="0">
        \(rows)                </LazyVStack>
            </ScrollView>
        </VStack>
        """
    }()
}

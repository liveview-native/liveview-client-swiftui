import Foundation

extension ShowcaseFixtures {

    // MARK: - Watch Screen 1: Counter & Live Diffs (/counter)

    public static let watchCounterVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text id="counter-value" style="font(Font.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)">0</Text>
                <Text id="counter-status" style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Ready - 0 interactions</Text>
            </VStack>

            <HStack spacing="6">
                <Button id="btn-counter-decrement" style="buttonStyle(.bordered).buttonBorderShape(.capsule)">
                    <Label systemImage="minus" style="frame(maxWidth: .infinity)">
                        <Text style="font(.callout).bold().monospacedDigit()">-1</Text>
                    </Label>
                </Button>
                <Button id="btn-counter-increment" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                    <Label systemImage="plus" style="frame(maxWidth: .infinity)">
                        <Text style="font(.callout).bold().monospacedDigit()">+1</Text>
                    </Label>
                </Button>
            </HStack>

            <HStack spacing="6">
                <Button id="btn-counter-sub-ten" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text style="font(.caption).bold().monospacedDigit().frame(maxWidth: .infinity)">-10</Text>
                </Button>
                <Button id="btn-counter-add-ten" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text style="font(.caption).bold().monospacedDigit().frame(maxWidth: .infinity)">+10</Text>
                </Button>
            </HStack>

            <Button id="btn-counter-reset" role="destructive" style="buttonStyle(.bordered).controlSize(.small)">
                <Label systemImage="arrow.counterclockwise" style="frame(maxWidth: .infinity)">
                    <Text style="font(.caption)">Reset</Text>
                </Label>
            </Button>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack spacing="6">
                    <Image systemName="waveform.path.ecg" style="font(.caption).foregroundStyle(.blue)" />
                    <Text style="font(.caption).bold()">Recent Diffs</Text>
                </HStack>
                <Text id="counter-history" style="font(.caption2).monospaced().foregroundStyle(.secondary).lineSpacing(2).frame(maxWidth: .infinity, alignment: .leading)">No diffs yet</Text>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 2: Typography & Text (/typography)

    public static let watchTypographyVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">Typography</Text>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.blue)">TYPE SCALE</Text>
                <Text style="font(.title2).bold().lineLimit(1).minimumScaleFactor(0.8)">Title 2</Text>
                <Divider />
                <HStack>
                    <Text style="font(.title3).lineLimit(1).minimumScaleFactor(0.8)">Title 3</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.title3</Text>
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.headline).lineLimit(1)">Headline</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.headline</Text>
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.body).lineLimit(1)">Body</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.body</Text>
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.callout).lineLimit(1)">Callout</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.callout</Text>
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.footnote).lineLimit(1)">Footnote</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.footnote</Text>
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).lineLimit(1)">Caption</Text>
                    <Spacer />
                    <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">.caption</Text>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.purple)">DESIGNS &amp; WEIGHTS</Text>
                <HStack>
                    <Text style="font(.callout).fontDesign(.default)">Default</Text>
                    <Spacer />
                    <Text style="font(.callout).fontDesign(.rounded)">Rounded</Text>
                </HStack>
                <HStack>
                    <Text style="font(.callout).fontDesign(.serif)">Serif</Text>
                    <Spacer />
                    <Text style="font(.callout).fontDesign(.monospaced)">Mono</Text>
                </HStack>
                <Divider />
                <LazyVGrid columns="flexible, flexible" alignment="leading" spacing="6">
                    <Text style="font(.caption).fontWeight(.light).frame(maxWidth: .infinity, alignment: .leading)">Light</Text>
                    <Text style="font(.caption).fontWeight(.regular).frame(maxWidth: .infinity, alignment: .leading)">Regular</Text>
                    <Text style="font(.caption).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)">Semibold</Text>
                    <Text style="font(.caption).fontWeight(.bold).frame(maxWidth: .infinity, alignment: .leading)">Bold</Text>
                    <Text style="font(.caption).fontWeight(.heavy).frame(maxWidth: .infinity, alignment: .leading)">Heavy</Text>
                    <Text style="font(.caption).fontWeight(.black).frame(maxWidth: .infinity, alignment: .leading)">Black</Text>
                </LazyVGrid>
                <Divider />
                <HStack>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Tabular</Text>
                    <Spacer />
                    <Text style="font(.caption).monospacedDigit().bold()">01:23:45</Text>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.orange)">INLINE &amp; MARKDOWN</Text>
                <Text style="font(.footnote).lineSpacing(2)">
                    <Text style="bold().foregroundStyle(.blue)">Fyre</Text> <Text style="foregroundStyle(.orange)"><Image systemName="bolt.fill" /></Text> <Text style="italic().foregroundStyle(.purple)">spans</Text>, <Text style="underline(true, color: .teal)">accent</Text>, <Text style="strikethrough()">old</Text> &amp; <Text style="monospaced().foregroundStyle(.pink)">code</Text>
                </Text>
                <Divider />
                <Text markdown="**Bold**, *italic*, ~~strike~~ &amp; `code`" style="font(.footnote).lineSpacing(2)" />
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.teal)">FORMATTERS</Text>
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">USD</Text>
                    <Spacer />
                    <Text format="currency" currencyCode="USD" value="1249.95" style="font(.caption).bold().monospacedDigit()" />
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Percent</Text>
                    <Spacer />
                    <Text format="percent" value="0.875" style="font(.caption).bold().monospacedDigit()" />
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Number</Text>
                    <Spacer />
                    <Text format="number" value="1234567" style="font(.caption).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)" />
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Date</Text>
                    <Spacer />
                    <Text date="2026-12-09T20:00:00Z" dateStyle="date" style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)" />
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Time</Text>
                    <Spacer />
                    <Text date="2026-12-09T20:00:00Z" dateStyle="time" style="font(.caption).monospacedDigit()" />
                </HStack>
                <Divider />
                <HStack>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Relative</Text>
                    <Spacer />
                    <Text date="2026-12-09T20:00:00Z" dateStyle="relative" style="font(.caption).monospacedDigit().foregroundStyle(.blue).lineLimit(1).minimumScaleFactor(0.75)" />
                </HStack>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 3: Buttons & Controls (/buttons)

    public static let watchButtonsAndMenusVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">Buttons</Text>

            <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.cyan.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack spacing="6">
                    <Image systemName="cursorarrow.click.2" style="font(.caption).foregroundStyle(.cyan)" />
                    <Text style="font(.caption2).bold().foregroundStyle(.cyan)">LAST EVENT</Text>
                </HStack>
                <Text id="buttons-last-action" style="font(.caption).monospaced().foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)">Tap any button</Text>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.secondary)">STYLES &amp; ROLES</Text>
                <HStack spacing="6">
                    <Button id="btn-demo-bordered" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Bordered</Text>
                    </Button>
                    <Button id="btn-demo-prominent" style="buttonStyle(.borderedProminent).controlSize(.small)">
                        <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Prominent</Text>
                    </Button>
                </HStack>
                <HStack spacing="6">
                    <Button id="btn-demo-borderless" style="buttonStyle(.borderless).controlSize(.small)">
                        <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Borderless</Text>
                    </Button>
                    <Button id="btn-shape-capsule" style="buttonStyle(.borderedProminent).controlSize(.small).buttonBorderShape(.capsule)">
                        <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Capsule</Text>
                    </Button>
                </HStack>
                <Button id="btn-role-destructive" role="destructive" style="buttonStyle(.borderedProminent).controlSize(.small)">
                    <Label systemImage="trash" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Delete</Text>
                    </Label>
                </Button>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.secondary)">FORMAT TOGGLES</Text>
                <HStack spacing="6">
                    <Button id="btn-cg-bold" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="bold" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)">Bold</Text>
                        </Label>
                    </Button>
                    <Button id="btn-cg-italic" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="italic" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)">Italic</Text>
                        </Label>
                    </Button>
                </HStack>
                <Button id="btn-cg-underline" style="buttonStyle(.bordered).controlSize(.small)">
                    <Label systemImage="underline" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Underline</Text>
                    </Label>
                </Button>
                <Text id="buttons-cg-status" style="font(.caption2).monospaced().foregroundStyle(.secondary)">None</Text>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.secondary)">DISABLED STATE</Text>
                <Toggle id="toggle-buttons-disabled" isOn="false">
                    <Text style="font(.caption)">Disable</Text>
                </Toggle>
                <Button id="btn-disabled-target" style="buttonStyle(.borderedProminent).disabled(false)">
                    <Label systemImage="paperplane.fill" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Submit</Text>
                    </Label>
                </Button>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 4: Form Controls (/forms)

    public static let watchFormsVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">Form Controls</Text>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.blue)">TEXT &amp; TOGGLE</Text>
                <TextField id="form-textfield" value="\(formsInitialText)" prompt="Name">
                    <Text>Display Name</Text>
                </TextField>
                <Toggle id="form-toggle" isOn="true">
                    <Text style="font(.caption)">Live Sync</Text>
                </Toggle>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack>
                    <Text style="font(.caption2).bold().foregroundStyle(.green)">OPACITY</Text>
                    <Spacer />
                    <Text id="sync-slider" style="font(.caption).bold().monospacedDigit().foregroundStyle(.green)">42</Text>
                </HStack>
                <Slider id="form-slider" value="42" lowerBound="0" upperBound="100" step="1">
                    <Text template="label">Opacity</Text>
                </Slider>
                <Divider />
                <Text style="font(.caption2).bold().foregroundStyle(.green)">BATCH SIZE</Text>
                <Stepper id="form-stepper" value="3" lowerBound="0" upperBound="20" step="1">
                    <Text id="form-stepper-label" style="font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)">Batch Size: 3</Text>
                </Stepper>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.purple)">RENDER TARGET</Text>
                <Picker id="form-picker" selection="swiftui">
                    <Text template="label">Target</Text>
                    <Group template="content">
                        <Text tag="swiftui">SwiftUI</Text>
                        <Text tag="metal">Metal</Text>
                        <Text tag="canvas">Canvas</Text>
                    </Group>
                </Picker>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.blue)">HOST STATE</Text>
                <HStack>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Name</Text>
                    <Spacer />
                    <Text id="sync-textfield" style="font(.caption2).monospaced().lineLimit(1).minimumScaleFactor(0.75)">\(formsInitialText)</Text>
                </HStack>
                <HStack>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Sync</Text>
                    <Spacer />
                    <Text id="sync-toggle" style="font(.caption2).monospaced()">true</Text>
                </HStack>
                <HStack>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Batch</Text>
                    <Spacer />
                    <Text id="sync-stepper" style="font(.caption2).monospacedDigit()">3</Text>
                </HStack>
                <HStack>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Target</Text>
                    <Spacer />
                    <Text id="sync-picker" style="font(.caption2).monospaced()">swiftui</Text>
                </HStack>
            </VStack>

            <Button id="btn-forms-reset" role="destructive" style="buttonStyle(.bordered).controlSize(.small)">
                <Label systemImage="arrow.counterclockwise" style="frame(maxWidth: .infinity)">
                    <Text style="font(.caption)">Reset Controls</Text>
                </Label>
            </Button>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 5: Indicators & States (/indicators)

    public static let watchIndicatorsVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Gauge id="ind-gauge-circular" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.accessoryCircular).tint(.green)">
                        <Text template="label">CPU</Text>
                        <Text id="ind-gauge-val-2" template="currentValueLabel">72</Text>
                        <Text template="minimumValueLabel">0</Text>
                        <Text template="maximumValueLabel">100</Text>
                    </Gauge>
                    <VStack alignment="leading" spacing="2">
                        <Text style="font(.headline)">CPU Load</Text>
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Live gauges</Text>
                    </VStack>
                </HStack>

                <Slider id="ind-gauge-slider" value="72" lowerBound="0" upperBound="100" step="1">
                    <Text template="label">Gauge Value</Text>
                </Slider>

                <Gauge id="ind-gauge-linear" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.accessoryLinear).tint(.blue)">
                    <Text template="label">Linear</Text>
                    <Text id="ind-gauge-val-1" template="currentValueLabel">72</Text>
                    <Text template="minimumValueLabel">0</Text>
                    <Text template="maximumValueLabel">100</Text>
                </Gauge>

                <Gauge id="ind-gauge-capacity" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.linearCapacity).tint(.orange)">
                    <Text template="label">Capacity</Text>
                    <Text id="ind-gauge-val-3" template="currentValueLabel">72</Text>
                    <Text template="minimumValueLabel">0</Text>
                    <Text template="maximumValueLabel">100</Text>
                </Gauge>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack>
                    <Text style="font(.caption).bold()">Sync Progress</Text>
                    <Spacer />
                    <Text id="ind-progress-label" style="font(.caption).bold().monospacedDigit().foregroundStyle(.blue)">65%</Text>
                </HStack>
                <ProgressView id="ind-progress" value="0.65" total="1.0" style="progressViewStyle(.linear).tint(.blue)" />
                <HStack spacing="6">
                    <Button id="btn-prog-minus" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text style="font(.caption).monospacedDigit().frame(maxWidth: .infinity)">-15%</Text>
                    </Button>
                    <Button id="btn-prog-plus" style="buttonStyle(.borderedProminent).controlSize(.small)">
                        <Text style="font(.caption).monospacedDigit().frame(maxWidth: .infinity)">+15%</Text>
                    </Button>
                </HStack>
                <Button id="btn-prog-complete" style="buttonStyle(.bordered).controlSize(.small)">
                    <Text style="font(.caption).monospacedDigit().frame(maxWidth: .infinity)">100%</Text>
                </Button>
                <Divider />
                <HStack spacing="8">
                    <ProgressView style="progressViewStyle(.circular)" />
                    <Text style="font(.caption).foregroundStyle(.secondary)">Activity</Text>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <ContentUnavailableView systemImage="wifi.slash" description="Check connection." style="frame(maxWidth: .infinity)">
                    <Text>Offline</Text>
                    <VStack spacing="6" template="actions">
                        <Button id="btn-ind-retry" style="buttonStyle(.borderedProminent).controlSize(.small)">
                            <Label systemImage="arrow.clockwise" style="frame(maxWidth: .infinity)">
                                <Text style="font(.caption)">Retry</Text>
                            </Label>
                        </Button>
                        <Text id="ind-retry-status" style="font(.caption2).monospaced().foregroundStyle(.secondary).multilineTextAlignment(.center)">Idle - 0 retries</Text>
                    </VStack>
                </ContentUnavailableView>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 6: Layout & Grids (/layout)

    public static let watchLayoutAndGridsVML: String = """
    <ScrollView id="layout-scroll">
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">Layout &amp; Grids</Text>

            <HStack alignment="center" spacing="10" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <ZStack alignment="bottomTrailing">
                    <RoundedRectangle cornerRadius="12" cornerStyle="continuous" style="fill(.linearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 42, height: 42)" />
                    <Image systemName="sparkles" style="font(.headline).foregroundStyle(.white).frame(width: 42, height: 42)" />
                    <Circle style="fill(.green).frame(width: 11, height: 11)" />
                </ZStack>
                <VStack alignment="leading" spacing="2">
                    <Text style="font(.subheadline).bold()">ZStack Badge</Text>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Layered live dot</Text>
                </VStack>
            </HStack>

            <VStack id="layout-lazy-vgrid" alignment="leading" spacing="6">
                <Text style="font(.caption2).bold().foregroundStyle(.mint)">ADAPTIVE GRID</Text>
                <LazyVGrid columns="adaptive(72)" spacing="6">
                    <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="square.stack.3d.up.fill" style="font(.callout).foregroundStyle(.blue)" />
                        <Text style="font(.caption).bold().lineLimit(1)">Stacks</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.mint.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="square.grid.2x2.fill" style="font(.callout).foregroundStyle(.mint)" />
                        <Text style="font(.caption).bold().lineLimit(1)">Grids</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="arrow.left.and.right.square.fill" style="font(.callout).foregroundStyle(.indigo)" />
                        <Text style="font(.caption).bold().lineLimit(1)">Adaptive</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="scroll.fill" style="font(.callout).foregroundStyle(.orange)" />
                        <Text style="font(.caption).bold().lineLimit(1)">Scroll</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>

            <VStack id="layout-grid" alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.teal)">2D GRID</Text>
                <Grid alignment="leading" horizontalSpacing="8" verticalSpacing="6">
                    <GridRow>
                        <Text style="font(.caption2).bold().foregroundStyle(.teal).padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).background(.teal.opacity(0.18), in: .rect(cornerRadius: 8, style: .continuous)).gridCellColumns(2)">Render Pipeline</Text>
                    </GridRow>
                    <GridRow>
                        <Text style="font(.caption).bold()">Parse</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">XML tree</Text>
                    </GridRow>
                    <Divider />
                    <GridRow>
                        <Text style="font(.caption).bold()">Resolve</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">LRU cache</Text>
                    </GridRow>
                    <Divider />
                    <GridRow>
                        <Text style="font(.caption).bold()">Commit</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Node diffs</Text>
                    </GridRow>
                </Grid>
            </VStack>

            <VStack id="layout-view-that-fits" alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.indigo)">VIEWTHATFITS</Text>
                <ViewThatFits axes="horizontal">
                    <HStack spacing="6" style="fixedSize(horizontal: true, vertical: false)">
                        <Text style="font(.caption2).bold().foregroundStyle(.green).padding(.horizontal, 10).padding(.vertical, 6).background(.green.opacity(0.18), in: .capsule)">Engine Ready</Text>
                        <Text style="font(.caption2).bold().foregroundStyle(.blue).padding(.horizontal, 10).padding(.vertical, 6).background(.blue.opacity(0.18), in: .capsule)">Wide Mode</Text>
                        <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 6).background(.purple.opacity(0.18), in: .capsule)">Adaptive Fit</Text>
                    </HStack>

                    <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <HStack spacing="6" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="checkmark.seal.fill" style="font(.caption).foregroundStyle(.green)" />
                            <Text style="font(.caption2).bold().foregroundStyle(.green)">Engine Ready</Text>
                        </HStack>
                        <HStack spacing="6" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="rectangle.split.1x2.fill" style="font(.caption).foregroundStyle(.blue)" />
                            <Text style="font(.caption2).bold().foregroundStyle(.blue)">Compact Stack</Text>
                        </HStack>
                    </VStack>
                </ViewThatFits>
            </VStack>

            <VStack id="layout-carousel" alignment="leading" spacing="6">
                <Text style="font(.caption2).bold().foregroundStyle(.orange)">CARD STRIP</Text>
                <ScrollView axes="horizontal" showsIndicators="false">
                    <LazyHStack spacing="6">
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(width: 112, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="1.circle.fill" style="font(.callout).foregroundStyle(.blue)" />
                            <Text style="font(.caption).bold()">VStack</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">Vertical</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(width: 112, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="2.circle.fill" style="font(.callout).foregroundStyle(.mint)" />
                            <Text style="font(.caption).bold()">HStack</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">Horizontal</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(width: 112, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="3.circle.fill" style="font(.callout).foregroundStyle(.indigo)" />
                            <Text style="font(.caption).bold()">ZStack</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">Layered</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(width: 112, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="4.circle.fill" style="font(.callout).foregroundStyle(.teal)" />
                            <Text style="font(.caption).bold()">Grid</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">2D Tracks</Text>
                        </VStack>
                    </LazyHStack>
                </ScrollView>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 7: Collections (/collections)

    private struct WatchCollectionItem {
        let id: String
        let component: String
        let status: String
        let filterKey: String
        let symbol: String
        let badge: String
        let statusColor: String
    }

    private static let watchCollectionCatalog: [WatchCollectionItem] = [
        WatchCollectionItem(
            id: "row-layout",
            component: "Stacks & Grids",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "square.grid.2x2.fill",
            badge: "Ready",
            statusColor: "green"
        ),
        WatchCollectionItem(
            id: "row-collections",
            component: "List & Badges",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "list.bullet.indent",
            badge: "Live",
            statusColor: "green"
        ),
        WatchCollectionItem(
            id: "row-table",
            component: "Platter Cards",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "rectangle.stack.fill",
            badge: "watchOS",
            statusColor: "green"
        ),
        WatchCollectionItem(
            id: "row-symbols",
            component: "Shapes & Symbols",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "sparkles",
            badge: "6 shapes",
            statusColor: "green"
        ),
        WatchCollectionItem(
            id: "row-charts",
            component: "Swift Charts",
            status: "Up Next",
            filterKey: "next",
            symbol: "chart.xyaxis.line",
            badge: "Next",
            statusColor: "orange"
        ),
        WatchCollectionItem(
            id: "row-shaders",
            component: "Metal Shaders",
            status: "Up Next",
            filterKey: "next",
            symbol: "wand.and.stars",
            badge: "Planned",
            statusColor: "orange"
        ),
    ]

    public static let watchCollectionsVML: String = watchCollectionsVML(filter: "all", selectedRow: nil)

    public static func watchCollectionsVML(filter: String, selectedRow: String?) -> String {
        let normalizedFilter: String
        switch filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "shipped":
            normalizedFilter = "shipped"
        case "next", "up next", "upnext":
            normalizedFilter = "next"
        default:
            normalizedFilter = "all"
        }

        let filteredItems: [WatchCollectionItem]
        if normalizedFilter == "all" {
            filteredItems = watchCollectionCatalog
        } else {
            filteredItems = watchCollectionCatalog.filter { $0.filterKey == normalizedFilter }
        }

        let allStyle = normalizedFilter == "all"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"
        let shippedStyle = normalizedFilter == "shipped"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"
        let nextStyle = normalizedFilter == "next"
            ? "buttonStyle(.borderedProminent).controlSize(.small)"
            : "buttonStyle(.bordered).controlSize(.small)"

        let cleanSelected = selectedRow?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSelection = (cleanSelected?.isEmpty == false) ? cleanSelected : nil

        let cardsXML = filteredItems.map { item in
            let title = watchXMLEscape(item.component)
            let subtitle = watchXMLEscape("\(item.status) · \(item.badge)")
            let bgStyle = (item.id == activeSelection)
                ? ".blue.opacity(0.24)"
                : ".quaternary.opacity(0.65)"
            return """
                        <HStack spacing="8" id="col-list-\(item.id)" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(\(bgStyle), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="\(item.symbol)" style="font(.callout).foregroundStyle(.\(item.statusColor))" />
                            <VStack alignment="leading" spacing="2">
                                <Text style="font(.caption).bold().lineLimit(1)">\(title)</Text>
                                <Text style="font(.caption2).foregroundStyle(.secondary).lineLimit(1)">\(subtitle)</Text>
                            </VStack>
                        </HStack>
            """
        }.joined(separator: "\n")

        return """
        <ScrollView id="collections-scroll">
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <HStack>
                    <Text style="font(.title3).bold()">Collections</Text>
                    <Spacer />
                    <Text id="col-filter-count" style="font(.caption2).monospacedDigit().foregroundStyle(.secondary)">\(filteredItems.count) shown</Text>
                </HStack>

                <VStack spacing="6">
                    <HStack spacing="6">
                        <Button id="btn-col-filter-all" style="\(allStyle)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">All</Text>
                        </Button>
                        <Button id="btn-col-filter-shipped" style="\(shippedStyle)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Shipped</Text>
                        </Button>
                    </HStack>
                    <Button id="btn-col-filter-next" style="\(nextStyle)">
                        <Text style="font(.caption).frame(maxWidth: .infinity)">Up Next</Text>
                    </Button>
                </VStack>

                <VStack alignment="leading" spacing="6">
        \(cardsXML)
                </VStack>

                <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Text style="font(.caption2).bold().foregroundStyle(.blue)">ARCHITECTURE</Text>
                    <HStack>
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Bridge</Text>
                        <Spacer />
                        <Text style="font(.caption2).bold()">RenderOp</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Registry</Text>
                        <Spacer />
                        <Text style="font(.caption2).bold()">ElementMap</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Styles</Text>
                        <Spacer />
                        <Text style="font(.caption2).bold()">LRU Cache</Text>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
        """
    }

    // MARK: - Watch Screen 8: Shapes, Colors & Effects (/graphics)

    public static let watchGraphicsAndEffectsVML: String = """
    <ScrollView id="graphics-scroll">
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">Shapes &amp; FX</Text>

            <LazyVGrid columns="adaptive(72)" spacing="6">
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <Circle style="fill(.blue).frame(width: 32, height: 32)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Circle</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <Capsule cornerStyle="continuous" style="fill(.mint).frame(width: 44, height: 22)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Capsule</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <Ellipse style="stroke(.purple, lineWidth: 3).frame(width: 44, height: 28)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Ellipse</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <Rectangle style="fill(.orange).frame(width: 32, height: 32)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Rect</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <RoundedRectangle cornerRadius="10" cornerStyle="continuous" style="fill(.linearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 38, height: 32)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Rounded</Text>
                </VStack>
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <ZStack style="frame(height: 36)">
                        <UnevenRoundedRectangle topLeadingRadius="14" bottomTrailingRadius="14" topTrailingRadius="3" bottomLeadingRadius="3" cornerStyle="continuous" style="stroke(.indigo, lineWidth: 3).frame(width: 38, height: 32)" />
                    </ZStack>
                    <Text style="font(.caption2).bold().lineLimit(1)">Uneven</Text>
                </VStack>
            </LazyVGrid>

            <VStack spacing="8" style="padding(10).frame(maxWidth: .infinity).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.blue)">TRIM RING</Text>
                <ZStack>
                    <Circle style="stroke(.gray.opacity(0.28), lineWidth: 8).frame(width: 78, height: 78)" />
                    <Circle id="gfx-trim-ring" style="trim(from: 0, to: 0.72).stroke(.blue, lineWidth: 8).rotationEffect(.degrees(-90)).frame(width: 78, height: 78)" />
                    <Text id="gfx-trim-label" style="font(.headline).bold().monospacedDigit()">72%</Text>
                </ZStack>
                <Slider id="gfx-trim-slider" value="72" lowerBound="0" upperBound="100">
                    <Text>Trim</Text>
                </Slider>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.purple)">LIVE EFFECTS</Text>

                <ZStack style="frame(maxWidth: .infinity, minHeight: 84).padding(.vertical, 4)">
                    <VStack id="gfx-fx-card" spacing="4" style="padding(12).frame(maxWidth: .infinity).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 14, style: .continuous)).foregroundStyle(.white).rotationEffect(.degrees(0)).opacity(1.0).blur(radius: 0)">
                        <Image systemName="sparkles" style="font(.title3).foregroundStyle(.white)" />
                        <Text style="font(.caption).bold().foregroundStyle(.white)">Live FX</Text>
                    </VStack>
                </ZStack>

                <VStack alignment="leading" spacing="4">
                    <HStack>
                        <Text style="font(.caption2).bold()">Rotate</Text>
                        <Spacer />
                        <Text id="gfx-rotation-val" style="font(.caption2).monospacedDigit().foregroundStyle(.secondary)">0°</Text>
                    </HStack>
                    <Slider id="gfx-rotation-slider" value="0" lowerBound="-180" upperBound="180">
                        <Text>Rotation</Text>
                    </Slider>
                </VStack>

                <VStack alignment="leading" spacing="4">
                    <HStack>
                        <Text style="font(.caption2).bold()">Opacity</Text>
                        <Spacer />
                        <Text id="gfx-opacity-val" style="font(.caption2).monospacedDigit().foregroundStyle(.secondary)">100%</Text>
                    </HStack>
                    <Slider id="gfx-opacity-slider" value="100" lowerBound="10" upperBound="100">
                        <Text>Opacity</Text>
                    </Slider>
                </VStack>

                <VStack alignment="leading" spacing="4">
                    <HStack>
                        <Text style="font(.caption2).bold()">Blur</Text>
                        <Spacer />
                        <Text id="gfx-blur-val" style="font(.caption2).monospacedDigit().foregroundStyle(.secondary)">0.0 pt</Text>
                    </HStack>
                    <Slider id="gfx-blur-slider" value="0" lowerBound="0" upperBound="12">
                        <Text>Blur</Text>
                    </Slider>
                </VStack>

                <Button id="btn-gfx-reset" style="buttonStyle(.bordered).controlSize(.small)">
                    <Label systemImage="arrow.counterclockwise" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Reset FX</Text>
                    </Label>
                </Button>
            </VStack>

            <VStack alignment="leading" spacing="6">
                <Text style="font(.caption2).bold().foregroundStyle(.orange)">COLOR SWATCHES</Text>
                <LazyVGrid columns="adaptive(72)" spacing="6">
                    <VStack alignment="leading" spacing="4" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Color name="blue" style="frame(height: 26).clipShape(.rect(cornerRadius: 6))" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Blue</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Color name="mint" style="frame(height: 26).clipShape(.rect(cornerRadius: 6))" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Mint</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Color name="#FF6B6B" style="frame(height: 26).clipShape(.rect(cornerRadius: 6))" />
                        <Text style="font(.caption2).bold().lineLimit(1)">#FF6B6B</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="4" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Color red="0.98" green="0.45" blue="0.15" colorSpace="displayP3" style="frame(height: 26).clipShape(.rect(cornerRadius: 6))" />
                        <Text style="font(.caption2).bold().lineLimit(1)">P3 Wide</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screen 9: Images & SF Symbols (/images)

    public static let watchImagesAndSymbolsVML: String = """
    <ScrollView id="media-scroll">
        <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
            <Text style="font(.title3).bold()">SF Symbols</Text>

            <VStack alignment="leading" spacing="6">
                <Text style="font(.caption2).bold().foregroundStyle(.orange)">RENDER MODES</Text>
                <LazyVGrid columns="flexible, flexible" spacing="6">
                    <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title3).symbolRenderingMode(.monochrome).foregroundStyle(.blue)" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Mono</Text>
                    </VStack>
                    <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.indigo)" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Hierarch</Text>
                    </VStack>
                    <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title3).symbolRenderingMode(.palette).foregroundStyle(.blue, .orange, .cyan)" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Palette</Text>
                    </VStack>
                    <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title3).symbolRenderingMode(.multicolor)" />
                        <Text style="font(.caption2).bold().lineLimit(1)">Multi</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <HStack>
                    <Text style="font(.caption2).bold().foregroundStyle(.green)">VARIABLE VALUE</Text>
                    <Spacer />
                    <Text id="media-var-label" style="font(.caption).bold().monospacedDigit().foregroundStyle(.blue)">65%</Text>
                </HStack>

                <LazyVGrid columns="flexible, flexible" spacing="6">
                    <VStack spacing="4" style="padding(8).frame(maxWidth: .infinity).background(.blue.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image id="media-sym-wifi" systemName="wifi" variableValue="0.65" style="font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.blue)" />
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Wi-Fi</Text>
                    </VStack>
                    <VStack spacing="4" style="padding(8).frame(maxWidth: .infinity).background(.green.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image id="media-sym-speaker" systemName="speaker.wave.3.fill" variableValue="0.65" style="font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.green)" />
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Audio</Text>
                    </VStack>
                    <VStack spacing="4" style="padding(8).frame(maxWidth: .infinity).background(.orange.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image id="media-sym-chart" systemName="chart.bar.fill" variableValue="0.65" style="font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.orange)" />
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Signal</Text>
                    </VStack>
                    <VStack spacing="4" style="padding(8).frame(maxWidth: .infinity).background(.purple.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image id="media-sym-cellular" systemName="cellularbars" variableValue="0.65" style="font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.purple)" />
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Cellular</Text>
                    </VStack>
                </LazyVGrid>

                <Slider id="media-var-slider" value="65" lowerBound="0" upperBound="100">
                    <Text>Variable Value</Text>
                </Slider>
            </VStack>

            <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.indigo)">ASYNC IMAGE</Text>

                <Button id="btn-media-load-async" style="buttonStyle(.borderedProminent).controlSize(.small)">
                    <Label systemImage="arrow.down.circle" style="frame(maxWidth: .infinity)">
                        <Text id="btn-media-load-async-label" style="font(.caption)">Load Image</Text>
                    </Label>
                </Button>

                <AsyncImage id="media-async-live" url="">
                    <VStack template="phase.empty" spacing="4" style="frame(maxWidth: .infinity, minHeight: 68).background(.blue.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <ProgressView style="progressViewStyle(.circular)" />
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Waiting</Text>
                    </VStack>
                    <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 132, height: 68).clipShape(.rect(cornerRadius: 10))" />
                    <VStack template="phase.failure" spacing="4" style="padding(8).frame(maxWidth: .infinity, minHeight: 68).background(.orange.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image systemName="wifi.exclamationmark" style="font(.callout).foregroundStyle(.orange)" />
                        <Text style="font(.caption2).bold().foregroundStyle(.orange)">Offline</Text>
                    </VStack>
                </AsyncImage>

                <AsyncImage id="media-async-fallback" url="https://127.0.0.1:1/fyre-demo-fallback.png">
                    <VStack template="phase.empty" spacing="4" style="frame(maxWidth: .infinity, minHeight: 56).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 10, style: .continuous))">
                        <ProgressView style="progressViewStyle(.circular)" />
                    </VStack>
                    <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 132, height: 56).clipShape(.rect(cornerRadius: 10))" />
                    <VStack template="phase.failure" spacing="4" style="padding(8).frame(maxWidth: .infinity, minHeight: 56).background(.red.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                        <Image systemName="photo.badge.exclamationmark" style="font(.callout).foregroundStyle(.red)" />
                        <Text style="font(.caption2).bold().foregroundStyle(.red)">Fallback</Text>
                    </VStack>
                </AsyncImage>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Watch Screens 10-13: Navigation & Sheets (/navigation, /detail/1, /detail/2, /navigation/sheet)

    public static let watchNavigationRootVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Navigation">
        <ScrollView style='navigationTitle("Navigation")'>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Text style="font(.caption2).bold().foregroundStyle(.blue)">PUSH STACK</Text>
                    <Button id="btn-nav-detail-1" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="1.circle.fill" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption)">Detail #1</Text>
                        </Label>
                    </Button>
                    <Button id="btn-nav-detail-2" style="buttonStyle(.bordered)">
                        <Label systemImage="2.circle.fill" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption)">Detail #2</Text>
                        </Label>
                    </Button>
                </VStack>

                <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Text style="font(.caption2).bold().foregroundStyle(.teal)">MODAL SHEET</Text>
                    <Button id="btn-nav-sheet" style="buttonStyle(.bordered)">
                        <Label systemImage="rectangle.bottomhalf.inset.filled" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption)">Open Sheet</Text>
                        </Label>
                    </Button>
                </VStack>

                <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Text style="font(.caption2).bold().foregroundStyle(.orange)">DIALOG BRIDGE</Text>
                    <HStack spacing="6">
                        <Button id="btn-dialog-alert" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Alert</Text>
                        </Button>
                        <Button id="btn-dialog-confirm" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)">Confirm</Text>
                        </Button>
                    </HStack>
                    <HStack>
                        <Text style="font(.caption2).foregroundStyle(.secondary)">Result</Text>
                        <Spacer />
                        <Text id="nav-dialog-status" style="font(.caption2).monospaced().foregroundStyle(.primary)">none</Text>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let watchDetail1VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #1">
        <ScrollView style='navigationTitle("Detail #1")'>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.blue.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Image systemName="1.circle.fill" style="font(.title2).foregroundStyle(.blue)" />
                    <Text style="font(.headline)">Detail #1</Text>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Stack depth 1</Text>
                </VStack>

                <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="arrow.right.circle" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Push Detail #2</Text>
                    </Label>
                </Button>

                <Button id="btn-nav-sheet" style="buttonStyle(.bordered)">
                    <Label systemImage="rectangle.bottomhalf.inset.filled" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Open Sheet</Text>
                    </Label>
                </Button>

                <Button id="btn-nav-back" style="buttonStyle(.borderless).controlSize(.small)">
                    <Text style="font(.caption).frame(maxWidth: .infinity)">Back to Root</Text>
                </Button>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let watchDetail2VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #2">
        <ScrollView style='navigationTitle("Detail #2")'>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.indigo.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Image systemName="2.circle.fill" style="font(.title2).foregroundStyle(.indigo)" />
                    <Text style="font(.headline)">Detail #2</Text>
                    <Text style="font(.caption2).foregroundStyle(.secondary)">Stack depth 2</Text>
                </VStack>

                <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="arrow.uturn.backward.circle" style="frame(maxWidth: .infinity)">
                        <Text style="font(.caption)">Pop to Root</Text>
                    </Label>
                </Button>

                <Button id="btn-nav-back" style="buttonStyle(.bordered)">
                    <Text style="font(.caption).frame(maxWidth: .infinity)">Back to #1</Text>
                </Button>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let watchNavigationSheetVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
        <ScrollView style='navigationTitle("Modal Sheet")'>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.teal.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Image systemName="rectangle.bottomhalf.inset.filled" style="font(.title2).foregroundStyle(.teal)" />
                    <Text style="font(.headline)">Native Sheet</Text>
                    <Text style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Modal presentation</Text>
                </VStack>

                <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent)">
                    <Text style="font(.caption).bold().frame(maxWidth: .infinity)">Dismiss</Text>
                </Button>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    // MARK: - Watch Screen 14: Resiliency & Diagnostics Lab (/resiliency)

    public static let watchResiliencyLabCleanVML: String = watchResiliencyLabVML(scenario: "clean")

    public static func watchResiliencyLabVML(scenario: String) -> String {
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
                        <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">&lt;vstack&gt; injected</Text>
                        <vstack spacing="6">
                            <HStack spacing="8" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="textformat.abc" style="font(.callout).foregroundStyle(.orange)" />
                                <Text style="font(.caption).bold()">Child Recovered</Text>
                            </HStack>
                        </vstack>
            """

        case "unknown":
            normalizedScenario = "unknown"
            badgeLabel = "FYRE-TAG-001"
            badgeColor = ".orange"
            sandboxBody = """
                        <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">&lt;MagicCarousel&gt; injected</Text>
                        <MagicCarousel autoplay="true">
                            <HStack spacing="8" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="sparkles" style="font(.callout).foregroundStyle(.orange)" />
                                <Text style="font(.caption).bold()">Fallback Rendered</Text>
                            </HStack>
                        </MagicCarousel>
            """

        case "bad-mods":
            normalizedScenario = "bad-mods"
            badgeLabel = "FYRE-MOD-001"
            badgeColor = ".purple"
            sandboxBody = """
                        <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">fakeMod().opacity(bad:)</Text>
                        <VStack alignment="leading" spacing="4" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.purple.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Text id="lab-bad-mods-text" style="fakeMod(1).opacity(bad: true).bold()">Bold survived!</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">Valid modifiers apply.</Text>
                        </VStack>
            """

        case "nan":
            normalizedScenario = "nan"
            badgeLabel = "FYRE-ATTR-001"
            badgeColor = ".indigo"
            sandboxBody = """
                        <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">value="NaN" 100...0</Text>
                        <VStack alignment="leading" spacing="6" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Slider id="lab-nan-slider" value="NaN" lowerBound="100" upperBound="0">
                                <Text template="label">Sanitized</Text>
                            </Slider>
                            <Gauge id="lab-nan-gauge" value="NaN" lowerBound="100" upperBound="0">
                                <Text template="label">Safe Gauge</Text>
                            </Gauge>
                        </VStack>
            """

        case "throw":
            normalizedScenario = "throw"
            badgeLabel = "FYRE-VIEW-001"
            badgeColor = ".red"
            sandboxBody = """
                        <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">&lt;SimulatedCrashView&gt;</Text>
                        <SimulatedCrashView id="lab-simulated-crash">
                            <HStack spacing="8" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                                <Image systemName="checkmark.shield.fill" style="font(.callout).foregroundStyle(.green)" />
                                <Text style="font(.caption).bold()">Child Recovered</Text>
                            </HStack>
                        </SimulatedCrashView>
                        <HStack spacing="8" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="hand.tap.fill" style="font(.callout).foregroundStyle(.blue)" />
                            <Text style="font(.caption).bold()">Sibling Live</Text>
                        </HStack>
            """

        default:
            normalizedScenario = "clean"
            badgeLabel = "Clean"
            badgeColor = ".green"
            sandboxBody = """
                        <HStack spacing="8" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.18), in: .rect(cornerRadius: 10, style: .continuous))">
                            <Image systemName="checkmark.seal.fill" style="font(.callout).foregroundStyle(.green)" />
                            <Text style="font(.caption).bold()">Zero Diagnostics</Text>
                        </HStack>
            """
        }

        return """
        <ScrollView>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <HStack spacing="6">
                    <Image systemName="shield.checkered" style="font(.headline).foregroundStyle(.red)" />
                    <Text style="font(.title3).bold()">Resiliency</Text>
                </HStack>

                <VStack id="lab-sandbox-card" alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <HStack spacing="6">
                        <Text id="lab-sandbox-scenario" style="font(.caption2).monospaced().foregroundStyle(.secondary).lineLimit(1)">\(normalizedScenario)</Text>
                        <Spacer />
                        <Text style="font(.caption2).bold().foregroundStyle(\(badgeColor)).padding(.horizontal, 8).padding(.vertical, 3).background(\(badgeColor).opacity(0.18), in: .capsule)">\(badgeLabel)</Text>
                    </HStack>
                    <Divider />
        \(sandboxBody)
                </VStack>

                <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                    <Text style="font(.caption2).bold().foregroundStyle(.secondary)">FAULT INJECTORS</Text>

                    <Button id="btn-lab-lowercase" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="textformat.abc" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">Lowercase Tag</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-unknown" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="questionmark.square.dashed" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">Unknown Tag</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-bad-mods" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="wand.and.stars.inverse" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">Bad Modifiers</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-nan" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="slider.horizontal.below.rectangle" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">NaN Ranges</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-throw" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="exclamationmark.octagon.fill" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">Throwing View</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-missing-route" style="buttonStyle(.bordered).controlSize(.small)">
                        <Label systemImage="network.slash" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).lineLimit(1)">404 Route</Text>
                        </Label>
                    </Button>

                    <Button id="btn-lab-reset" style="buttonStyle(.borderedProminent).controlSize(.small)">
                        <Label systemImage="arrow.counterclockwise" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption)">Reset Lab</Text>
                        </Label>
                    </Button>
                </VStack>
            </VStack>
        </ScrollView>
        """
    }

    // MARK: - Watch Screen 15: Live Burst Benchmark (/benchmark)

    public static let watchBenchmarkVML: String = {
        var rows = ""
        rows.reserveCapacity(benchmarkRowCount * 220)
        for index in 0..<benchmarkRowCount {
            let formattedIndex = String(format: "%02d", index)
            rows += """
                        <HStack spacing="6" style="padding(.horizontal, 8).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption2).monospaced().foregroundStyle(.secondary).frame(width: 24, alignment: .leading)">#\(formattedIndex)</Text>
                            <Text id="bench-cell-\(index)" style="font(.caption2).monospaced().lineLimit(1).minimumScaleFactor(0.75)">idle</Text>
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
        <ScrollView>
            <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title3).bold()">Benchmark</Text>

                <LazyVGrid columns="flexible, flexible" spacing="6" style="frame(maxWidth: .infinity)">
                    <VStack alignment="leading" spacing="2" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Text style="font(.caption2).foregroundStyle(.secondary).lineLimit(1)">Last</Text>
                        <Text id="bench-hud-last" style="font(.callout).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="2" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Text style="font(.caption2).foregroundStyle(.secondary).lineLimit(1)">p50</Text>
                        <Text id="bench-hud-p50" style="font(.callout).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="2" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Text style="font(.caption2).foregroundStyle(.secondary).lineLimit(1)">p95</Text>
                        <Text id="bench-hud-p95" style="font(.callout).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="2" style="padding(8).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 12, style: .continuous))">
                        <Text style="font(.caption2).foregroundStyle(.blue).lineLimit(1)">Runs</Text>
                        <Text id="bench-hud-runs" style="font(.callout).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)">0</Text>
                    </VStack>
                </LazyVGrid>

                <VStack spacing="6">
                    <Button id="btn-benchmark-burst" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="bolt.fill" style="frame(maxWidth: .infinity)">
                            <Text style="font(.caption).bold()">Run Burst</Text>
                        </Label>
                    </Button>
                    <Button id="btn-benchmark-series" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text style="font(.caption).frame(maxWidth: .infinity)">Run 10x</Text>
                    </Button>
                    <Button id="btn-benchmark-reset" role="destructive" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text style="font(.caption).frame(maxWidth: .infinity)">Reset</Text>
                    </Button>
                </VStack>

                <LazyVStack alignment="leading" spacing="0" style="background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
        \(rows)                </LazyVStack>
            </VStack>
        </ScrollView>
        """
    }()

    // MARK: - Clean Watch Document Catalog

    /// All 15 clean (non-adversarial) Apple Watch VML documents for automated validation tests.
    public static var allCleanWatchDocuments: [(name: String, vml: String)] {
        [
            ("watch-counter", watchCounterVML),
            ("watch-typography", watchTypographyVML),
            ("watch-vssStylesheets", watchVSSStylesheetsVML),
            ("watch-buttonsAndMenus", watchButtonsAndMenusVML),
            ("watch-forms", watchFormsVML),
            ("watch-indicators", watchIndicatorsVML),
            ("watch-layoutAndGrids", watchLayoutAndGridsVML),
            ("watch-collections", watchCollectionsVML),
            ("watch-graphicsAndEffects", watchGraphicsAndEffectsVML),
            ("watch-imagesAndSymbols", watchImagesAndSymbolsVML),
            ("watch-navigationRoot", watchNavigationRootVML),
            ("watch-detail1", watchDetail1VML),
            ("watch-detail2", watchDetail2VML),
            ("watch-navigationSheet", watchNavigationSheetVML),
            ("watch-resiliencyLabClean", watchResiliencyLabCleanVML),
            ("watch-benchmark", watchBenchmarkVML),
            ("watch-lifecycleAndPWA", watchLifecycleAndPWAVML),
            ("watch-lifecycleCached", watchLifecycleCachedVML),
            ("watch-lifecycleUncached", watchLifecycleUncachedVML),
        ]
    }

    // MARK: - Helpers

    private static func watchXMLEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

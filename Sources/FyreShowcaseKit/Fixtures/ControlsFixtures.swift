import Foundation

extension ShowcaseFixtures {
    // MARK: - Forms Initial Values

    public static let formsInitialText = "Fyre SwiftUI"
    public static let formsInitialEditorText = "Multi-line VML text editor synced via FyreControlState."
    public static let formsInitialDateISO = "2026-12-09T12:00:00Z"
    public static let formsInitialColorHex = "#3B82F6"

    // MARK: - Screen 3: Buttons, Menus & Links (/buttons)

    public static let buttonsAndMenusVML: String = """
    <ScrollView>
        <VStack spacing="20" style="padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title).bold()">Buttons, Menus &amp; Links</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Native SwiftUI button styles, semantic roles, control sizes, border shapes, ControlGroup, Menu, Link, ShareLink, and dynamic disabled state.</Text>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Button Styles</Text>

                <HStack spacing="10">
                    <Button id="btn-demo-automatic" style="buttonStyle(.automatic)">
                        <Text>Automatic</Text>
                    </Button>
                    <Button id="btn-demo-bordered" style="buttonStyle(.bordered)">
                        <Text>Bordered</Text>
                    </Button>
                    <Button id="btn-demo-prominent" style="buttonStyle(.borderedProminent)">
                        <Text>Prominent</Text>
                    </Button>
                </HStack>

                <HStack spacing="14">
                    <Button id="btn-demo-borderless" style="buttonStyle(.borderless)">
                        <Text>Borderless</Text>
                    </Button>
                    <Button id="btn-demo-plain" style="buttonStyle(.plain)">
                        <Text>Plain</Text>
                    </Button>
                </HStack>

                <HStack spacing="8" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">
                    <Image systemName="cursorarrow.click.2" style="foregroundStyle(.cyan)" />
                    <Text id="buttons-last-action" style="font(.caption).monospaced().foregroundStyle(.secondary)">Tap any button above to emit an activate event</Text>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Roles, Sizes &amp; Border Shapes</Text>

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Semantic Roles</Text>
                    <HStack spacing="10">
                        <Button id="btn-role-cancel" role="cancel" style="buttonStyle(.bordered)">
                            <Text>Cancel Role</Text>
                        </Button>
                        <Button id="btn-role-destructive" role="destructive" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="trash">
                                <Text>Delete</Text>
                            </Label>
                        </Button>
                    </HStack>
                </VStack>

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Control Sizes</Text>
                    <HStack spacing="10">
                        <Button id="btn-size-mini" style="buttonStyle(.bordered).controlSize(.mini)">
                            <Text>Mini</Text>
                        </Button>
                        <Button id="btn-size-small" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text>Small</Text>
                        </Button>
                        <Button id="btn-size-regular" style="buttonStyle(.bordered).controlSize(.regular)">
                            <Text>Regular</Text>
                        </Button>
                    </HStack>
                    <Button id="btn-size-large" style="buttonStyle(.borderedProminent).controlSize(.large)">
                        <Text>Large Control Size</Text>
                    </Button>
                </VStack>

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Border Shapes</Text>
                    <HStack spacing="10">
                        <Button id="btn-shape-capsule" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                            <Text>Capsule</Text>
                        </Button>
                        <Button id="btn-shape-rounded" style="buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle)">
                            <Text>Rounded Rect</Text>
                        </Button>
                    </HStack>
                </VStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">ControlGroup</Text>
                <ControlGroup>
                    <Button id="btn-cg-bold">
                        <Label systemImage="bold">
                            <Text>Bold</Text>
                        </Label>
                    </Button>
                    <Button id="btn-cg-italic">
                        <Label systemImage="italic">
                            <Text>Italic</Text>
                        </Label>
                    </Button>
                    <Button id="btn-cg-underline">
                        <Label systemImage="underline">
                            <Text>Underline</Text>
                        </Label>
                    </Button>
                </ControlGroup>
                <Text id="buttons-cg-status" style="font(.caption).monospaced().foregroundStyle(.secondary)">Formatting: None</Text>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Menu</Text>
                <HStack>
                    <Menu>
                        <Label template="label" systemImage="ellipsis.circle">
                            <Text>Choose Action</Text>
                        </Label>
                        <Button id="btn-menu-share">
                            <Label systemImage="square.and.arrow.up">
                                <Text>Share</Text>
                            </Label>
                        </Button>
                        <Button id="btn-menu-duplicate">
                            <Label systemImage="doc.on.doc">
                                <Text>Duplicate</Text>
                            </Label>
                        </Button>
                        <Button id="btn-menu-archive">
                            <Label systemImage="archivebox">
                                <Text>Archive</Text>
                            </Label>
                        </Button>
                        <Divider />
                        <Button id="btn-menu-delete" role="destructive">
                            <Label systemImage="trash">
                                <Text>Delete</Text>
                            </Label>
                        </Button>
                    </Menu>
                    <Spacer />
                </HStack>
                <Text id="buttons-menu-status" style="font(.caption).monospaced().foregroundStyle(.secondary)">Last menu action: None</Text>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">External Links &amp; Sharing</Text>
                <HStack spacing="12">
                    <Link destination="https://developer.apple.com/xcode/swiftui/" external="true" style="buttonStyle(.bordered)">
                        <Label systemImage="safari">
                            <Text>SwiftUI Docs</Text>
                        </Label>
                    </Link>
                    <ShareLink item="https://fyre.dev" subject="Fyre SwiftUI" style="buttonStyle(.bordered)">
                        <Label systemImage="square.and.arrow.up">
                            <Text>Share Fyre</Text>
                        </Label>
                    </ShareLink>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Disabled State</Text>
                <Toggle id="toggle-buttons-disabled" isOn="false">
                    <Text>Disable Target Button</Text>
                </Toggle>
                <Button id="btn-disabled-target" style="buttonStyle(.borderedProminent).disabled(false)">
                    <Label systemImage="paperplane.fill">
                        <Text>Submit Action</Text>
                    </Label>
                </Button>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 4: Form Controls (/forms)

    public static let formsVML: String = """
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
            <Picker id="form-picker-segmented" selection="system" style="pickerStyle(.segmented)">
                <Text template="label">Appearance</Text>
                <Group template="content">
                    <Text tag="system">System</Text>
                    <Text tag="light">Light</Text>
                    <Text tag="dark">Dark</Text>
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
                <Text template="label">Appearance</Text>
                <Text id="sync-picker-segmented" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">system</Text>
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

    // MARK: - Screen 5: Indicators & States (/indicators)

    public static let indicatorsVML: String = """
    <ScrollView>
        <VStack spacing="20" style="padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title).bold()">Indicators &amp; States</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Determinate and indeterminate ProgressView, Slider-driven Gauges across supported styles, and native ContentUnavailableView states.</Text>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Progress Indicators</Text>

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack>
                        <Text style="font(.subheadline).bold()">Asset Synchronization</Text>
                        <Spacer />
                        <Text id="ind-progress-label" style="font(.callout).bold().monospacedDigit().foregroundStyle(.blue)">65%</Text>
                    </HStack>
                    <ProgressView id="ind-progress" value="0.65" total="1.0" style="progressViewStyle(.linear).tint(.blue)" />
                    <HStack spacing="10" style="padding(.top, 4)">
                        <Button id="btn-prog-minus" style="buttonStyle(.bordered)">
                            <Text>-15%</Text>
                        </Button>
                        <Button id="btn-prog-plus" style="buttonStyle(.borderedProminent)">
                            <Text>+15%</Text>
                        </Button>
                        <Spacer />
                        <Button id="btn-prog-complete" style="buttonStyle(.bordered)">
                            <Text>100%</Text>
                        </Button>
                    </HStack>
                </VStack>

                <Divider />

                <HStack spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <ProgressView style="progressViewStyle(.circular)" />
                    <VStack alignment="leading" spacing="2">
                        <Text style="font(.subheadline).bold()">Indeterminate Activity</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Circular spinner styled with progressViewStyle(.circular)</Text>
                    </VStack>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="16" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Live Interactive Gauges</Text>

                <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Drag the slider to update all three gauges simultaneously</Text>
                    <Slider id="ind-gauge-slider" value="72" lowerBound="0" upperBound="100" step="1">
                        <Text template="label">Gauge Value</Text>
                        <Text template="minimumValueLabel">0</Text>
                        <Text template="maximumValueLabel">100</Text>
                    </Slider>
                </VStack>

                <Divider />

                <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">gaugeStyle(.accessoryLinear)</Text>
                    <Gauge id="ind-gauge-linear" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.accessoryLinear).tint(.blue)">
                        <Text template="label">Load</Text>
                        <Text id="ind-gauge-val-1" template="currentValueLabel">72</Text>
                        <Text template="minimumValueLabel">0</Text>
                        <Text template="maximumValueLabel">100</Text>
                    </Gauge>
                </VStack>

                <Divider />

                <HStack spacing="16" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <VStack alignment="leading" spacing="2">
                        <Text style="font(.subheadline).bold()">Accessory Circular</Text>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">gaugeStyle(.accessoryCircular)</Text>
                    </VStack>
                    <Spacer />
                    <Gauge id="ind-gauge-circular" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.accessoryCircular).tint(.green)">
                        <Text template="label">CPU</Text>
                        <Text id="ind-gauge-val-2" template="currentValueLabel">72</Text>
                        <Text template="minimumValueLabel">0</Text>
                        <Text template="maximumValueLabel">100</Text>
                    </Gauge>
                </HStack>

                <Divider />

                <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">gaugeStyle(.linearCapacity)</Text>
                    <Gauge id="ind-gauge-capacity" value="72" lowerBound="0" upperBound="100" style="gaugeStyle(.linearCapacity).tint(.orange)">
                        <Text template="label">Capacity</Text>
                        <Text id="ind-gauge-val-3" template="currentValueLabel">72</Text>
                        <Text template="minimumValueLabel">0</Text>
                        <Text template="maximumValueLabel">100</Text>
                    </Gauge>
                </VStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Search Empty State</Text>
                <ContentUnavailableView search="quantum widgets" style="frame(maxWidth: .infinity, minHeight: 150)" />
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Custom Offline State</Text>
                <ContentUnavailableView systemImage="wifi.slash" description="Unable to reach the live server. Check your connection and try again." style="frame(maxWidth: .infinity, minHeight: 180)">
                    <Text>You Are Offline</Text>
                    <VStack spacing="8" template="actions">
                        <Button id="btn-ind-retry" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="arrow.clockwise">
                                <Text>Retry Connection</Text>
                            </Label>
                        </Button>
                        <Text id="ind-retry-status" style="font(.caption).monospaced().foregroundStyle(.secondary)">Idle - 0 retries</Text>
                    </VStack>
                </ContentUnavailableView>
            </VStack>
        </VStack>
    </ScrollView>
    """
}

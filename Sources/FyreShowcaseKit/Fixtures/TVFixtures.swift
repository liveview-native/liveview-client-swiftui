import Foundation

extension ShowcaseFixtures {
    // MARK: - Apple TV (tvOS) 10-Foot Widescreen Showcase Fixtures

    /// All 15 clean (non-adversarial) Apple TV VML documents registered for tvOS showcase routes.
    public static var allCleanTVDocuments: [(name: String, vml: String)] {
        [
            ("tvCounter", tvCounterVML),
            ("tvTypography", tvTypographyVML),
            ("tvVSSStylesheets", tvVSSStylesheetsVML),
            ("tvButtonsAndMenus", tvButtonsAndMenusVML),
            ("tvForms", tvFormsVML),
            ("tvIndicators", tvIndicatorsVML),
            ("tvLayoutAndGrids", tvLayoutAndGridsVML),
            ("tvCollections", tvCollectionsVML),
            ("tvGraphicsAndEffects", tvGraphicsAndEffectsVML),
            ("tvAnimations", tvAnimationsVML),
            ("tvImagesAndSymbols", tvImagesAndSymbolsVML),
            ("tvNavigationRoot", tvNavigationRootVML),
            ("tvDetail1", tvDetail1VML),
            ("tvDetail2", tvDetail2VML),
            ("tvNavigationSheet", tvNavigationSheetVML),
            ("tvResiliencyLabClean", tvResiliencyLabCleanVML),
            ("tvBenchmark", tvBenchmarkVML),
            ("tvLifecycleAndPWA", tvLifecycleAndPWAVML),
            ("tvLifecycleCached", tvLifecycleCachedVML),
            ("tvLifecycleUncached", tvLifecycleUncachedVML),
        ]
    }

    // MARK: - Screen 1: Counter & Live Diffs (/counter)

    public static let tvCounterVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Counter &amp; Live Diffs</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">Each Siri Remote press sends a trusted activate event and commits atomic RenderOp.setText diffs without re-parsing the view tree.</Text>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="center" spacing="24" style="padding(44).frame(maxWidth: .infinity, minHeight: 420).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text id="counter-value" style="font(Font.system(size: 120, weight: .semibold, design: .rounded)).monospacedDigit()">0</Text>
                    <Text id="counter-status" style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Ready - 0 interactions</Text>
                    <Divider />
                    <HStack spacing="12">
                        <Image systemName="bolt.horizontal.circle.fill" style="font(.callout).foregroundStyle(.blue)" />
                        <Text style="font(.caption).foregroundStyle(.secondary)">Single-node diffing keeps sibling views untouched.</Text>
                    </HStack>
                </VStack>

                <VStack alignment="leading" spacing="32" style="padding(44).frame(maxWidth: .infinity, minHeight: 420, alignment: .topLeading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text style="font(.headline)">Remote Controls</Text>

                    <HStack spacing="32" style="frame(maxWidth: .infinity)">
                        <Button id="btn-counter-decrement" style="buttonStyle(.bordered).buttonBorderShape(.capsule)">
                            <Label systemImage="minus" style="frame(maxWidth: .infinity)">
                                <Text>-1</Text>
                            </Label>
                        </Button>
                        <Button id="btn-counter-increment" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                            <Label systemImage="plus" style="frame(maxWidth: .infinity)">
                                <Text>+1</Text>
                            </Label>
                        </Button>
                    </HStack>

                    <HStack spacing="32" style="frame(maxWidth: .infinity)">
                        <Button id="btn-counter-sub-ten" style="buttonStyle(.bordered)">
                            <Label systemImage="backward.fill" style="frame(maxWidth: .infinity)">
                                <Text>-10</Text>
                            </Label>
                        </Button>
                        <Button id="btn-counter-add-ten" style="buttonStyle(.bordered)">
                            <Label systemImage="forward.fill" style="frame(maxWidth: .infinity)">
                                <Text>+10</Text>
                            </Label>
                        </Button>
                    </HStack>

                    <Button id="btn-counter-reset" role="destructive" style="buttonStyle(.bordered)">
                        <Label systemImage="arrow.counterclockwise" style="frame(maxWidth: .infinity)">
                            <Text>Reset Counter</Text>
                        </Label>
                    </Button>
                </VStack>
            </HStack>

            <VStack alignment="leading" spacing="16" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <HStack spacing="14">
                    <Image systemName="waveform.path.ecg" style="font(.headline).foregroundStyle(.blue)" />
                    <Text style="font(.headline)">Recent Atomic Diffs</Text>
                </HStack>
                <Text id="counter-history" style="font(.callout).monospaced().foregroundStyle(.secondary).lineSpacing(6).frame(maxWidth: .infinity, alignment: .leading)">No diffs applied yet - select any button above.</Text>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 2: Typography & Text (/typography)

    public static let tvTypographyVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Typography &amp; Text</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">Living-room Dynamic Type scale, font designs, weights, inline composed spans, Markdown, and live value formatters.</Text>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="18" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                    <Text style="font(.headline)">10-Foot Type Scale</Text>
                    <Divider />
                    <HStack>
                        <Text style="font(.title).lineLimit(1).minimumScaleFactor(0.75)">Title</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.title</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.title2).lineLimit(1).minimumScaleFactor(0.85)">Title 2</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.title2</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.title3)">Title 3</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.title3</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.headline)">Headline</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.headline</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.subheadline)">Subheadline</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.subheadline</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.body)">Body Copy</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.body</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout)">Callout</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.callout</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.caption)">Caption</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.caption</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.caption2)">Caption 2</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.caption2</Text>
                    </HStack>
                </VStack>

                <VStack alignment="leading" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                    <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                        <Text style="font(.headline)">Font Designs &amp; Weights</Text>
                        <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <HStack>
                                <Text style="font(.callout).fontDesign(.default)">Default Sans</Text>
                                <Spacer />
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.default</Text>
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).fontDesign(.rounded)">Rounded Design</Text>
                                <Spacer />
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.rounded</Text>
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).fontDesign(.serif)">Serif Design</Text>
                                <Spacer />
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.serif</Text>
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).fontDesign(.monospaced)">Monospaced</Text>
                                <Spacer />
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.monospaced</Text>
                            </HStack>
                        </VStack>

                        <Divider />

                        <LazyVGrid columns="flexible, flexible" alignment="leading" spacing="14">
                            <Text style="font(.callout).fontWeight(.ultraLight).frame(maxWidth: .infinity, alignment: .leading)">Ultra Light</Text>
                            <Text style="font(.callout).fontWeight(.light).frame(maxWidth: .infinity, alignment: .leading)">Light</Text>
                            <Text style="font(.callout).fontWeight(.regular).frame(maxWidth: .infinity, alignment: .leading)">Regular</Text>
                            <Text style="font(.callout).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)">Medium</Text>
                            <Text style="font(.callout).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)">Semibold</Text>
                            <Text style="font(.callout).fontWeight(.bold).frame(maxWidth: .infinity, alignment: .leading)">Bold</Text>
                            <Text style="font(.callout).fontWeight(.heavy).frame(maxWidth: .infinity, alignment: .leading)">Heavy</Text>
                            <Text style="font(.callout).fontWeight(.black).frame(maxWidth: .infinity, alignment: .leading)">Black</Text>
                        </LazyVGrid>
                    </VStack>

                    <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                        <Text style="font(.headline)">Composed Text &amp; Formatters</Text>

                        <Text style="font(.callout).lineSpacing(6)">
                            Build native TV views with <Text style="bold().foregroundStyle(.blue)">Fyre</Text> <Text style="foregroundStyle(.orange)"><Image systemName="bolt.fill" /></Text> using <Text style="italic().foregroundStyle(.purple)">nested spans</Text>, <Text style="underline(true, pattern: .dot, color: .cyan)">accents</Text>, <Text style="strikethrough(true, color: .red)">edits</Text>, and <Text style="monospaced().foregroundStyle(.pink)">code</Text>.
                        </Text>

                        <Text markdown="Native **AttributedString** renders *italics*, **bold**, ~~strikethrough~~, and `inline code`." style="font(.callout).foregroundStyle(.secondary).lineSpacing(6)" />

                        <Divider />

                        <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <HStack>
                                <Text style="font(.callout).foregroundStyle(.secondary)">Currency</Text>
                                <Spacer />
                                <Text format="currency" currencyCode="USD" value="1249.95" style="font(.callout).bold().monospacedDigit()" />
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).foregroundStyle(.secondary)">Percent</Text>
                                <Spacer />
                                <Text format="percent" value="0.875" style="font(.callout).bold().monospacedDigit()" />
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).foregroundStyle(.secondary)">Number</Text>
                                <Spacer />
                                <Text format="number" value="1234567.89" style="font(.callout).bold().monospacedDigit()" />
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).foregroundStyle(.secondary)">Release Date</Text>
                                <Spacer />
                                <Text date="2026-12-09T20:00:00Z" dateStyle="date" style="font(.callout).monospacedDigit().foregroundStyle(.blue)" />
                            </HStack>
                            <HStack>
                                <Text style="font(.callout).foregroundStyle(.secondary)">Tabular Digits</Text>
                                <Spacer />
                                <Text style="font(.callout).monospacedDigit().bold()">01:23:45.678</Text>
                            </HStack>
                        </VStack>
                    </VStack>
                </VStack>
            </HStack>

            <VStack alignment="center" spacing="12" style="padding(32).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                <Text style="font(.caption).bold().tracking(2).foregroundStyle(.purple)">TRACKING(2) &amp; BALANCED LINE SPACING</Text>
                <Text style="font(.callout).foregroundStyle(.secondary).lineSpacing(6).multilineTextAlignment(.center).frame(maxWidth: 960)">Multi-line living-room copy with generous lineSpacing(6) and multilineTextAlignment(.center) stays effortless to read from across the room.</Text>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 3: Buttons, Menus & States (/buttons)

    public static let tvButtonsAndMenusVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Buttons, Menus &amp; States</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">Focus-spaced SwiftUI button styles, semantic roles, border shapes, native Menus, and live disabled state toggles.</Text>
            </VStack>

            <HStack spacing="18" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <Image systemName="cursorarrow.click.2" style="font(.headline).foregroundStyle(.cyan)" />
                <Text id="buttons-last-action" style="font(.callout).monospaced().foregroundStyle(.primary)">Select any button below to emit an activate event</Text>
            </HStack>

            <VStack alignment="leading" spacing="32" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <Text style="font(.headline)">Button Styles</Text>

                <HStack spacing="32">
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

                <HStack spacing="32">
                    <Button id="btn-demo-borderless" style="buttonStyle(.borderless)">
                        <Text>Borderless</Text>
                    </Button>
                    <Button id="btn-demo-plain" style="buttonStyle(.plain)">
                        <Text>Plain</Text>
                    </Button>
                </HStack>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="32" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <VStack alignment="leading" spacing="24" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.headline)">Semantic Roles</Text>
                        <HStack spacing="32">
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

                    <VStack alignment="leading" spacing="24" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.headline)">Border Shapes</Text>
                        <HStack spacing="32">
                            <Button id="btn-shape-capsule" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                                <Text>Capsule</Text>
                            </Button>
                            <Button id="btn-shape-rounded" style="buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle)">
                                <Text>Rounded Rect</Text>
                            </Button>
                        </HStack>
                    </VStack>
                </VStack>

                <VStack alignment="leading" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                    <VStack alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Native Menu</Text>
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
                        <Text id="buttons-menu-status" style="font(.callout).monospaced().foregroundStyle(.secondary)">Last menu action: None</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Dynamic Disabled State</Text>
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
            </HStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 4: Form Controls (/forms)

    public static let tvFormsVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Form Controls</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">tvOS-native inputs synchronized live via FyreControlState to the Host State Mirror.</Text>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="32" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text style="font(.headline)">Interactive Inputs</Text>

                    <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.caption).bold().foregroundStyle(.secondary)">Display Name</Text>
                        <TextField id="form-textfield" value="\(formsInitialText)" prompt="Enter display name">
                            <Text>Display Name</Text>
                        </TextField>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.caption).bold().foregroundStyle(.secondary)">Passphrase</Text>
                        <SecureField id="form-securefield" value="" prompt="Enter passphrase">
                            <Text>Passphrase</Text>
                        </SecureField>
                    </VStack>

                    <Toggle id="form-toggle" isOn="true">
                        <Text>Live Sync Enabled</Text>
                    </Toggle>

                    <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.caption).bold().foregroundStyle(.secondary)">Render Target</Text>
                        <Picker id="form-picker" selection="swiftui" style="pickerStyle(.menu)">
                            <Text template="label">Render Target</Text>
                            <Group template="content">
                                <Text tag="swiftui">SwiftUI</Text>
                                <Text tag="metal">Metal</Text>
                                <Text tag="canvas">Canvas</Text>
                            </Group>
                        </Picker>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.caption).bold().foregroundStyle(.secondary)">Appearance</Text>
                        <Picker id="form-picker-segmented" selection="system" style="pickerStyle(.segmented)">
                            <Text template="label">Appearance</Text>
                            <Group template="content">
                                <Text tag="system">System</Text>
                                <Text tag="light">Light</Text>
                                <Text tag="dark">Dark</Text>
                            </Group>
                        </Picker>
                    </VStack>

                    <Button id="btn-forms-reset" role="destructive" style="buttonStyle(.bordered)">
                        <Label systemImage="arrow.counterclockwise">
                            <Text>Reset All Controls</Text>
                        </Label>
                    </Button>
                </VStack>

                <VStack alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.headline)">Host State Mirror</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Values echoed back from LocalVMLMockHost via atomic diffs.</Text>
                    </VStack>

                    <Divider />

                    <LabeledContent>
                        <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Display Name</Text>
                        <Text id="sync-textfield" template="content" style="font(.callout).monospaced().bold().foregroundStyle(.blue)">\(formsInitialText)</Text>
                    </LabeledContent>
                    <Divider />
                    <LabeledContent>
                        <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Passphrase</Text>
                        <Text id="sync-securefield" template="content" style="font(.callout).monospaced().foregroundStyle(.secondary)">0 chars</Text>
                    </LabeledContent>
                    <Divider />
                    <LabeledContent>
                        <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Live Sync</Text>
                        <Text id="sync-toggle" template="content" style="font(.callout).monospaced().bold().foregroundStyle(.green)">true</Text>
                    </LabeledContent>
                    <Divider />
                    <LabeledContent>
                        <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Render Target</Text>
                        <Text id="sync-picker" template="content" style="font(.callout).monospaced().bold().foregroundStyle(.indigo)">swiftui</Text>
                    </LabeledContent>
                    <Divider />
                    <LabeledContent>
                        <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Appearance</Text>
                        <Text id="sync-picker-segmented" template="content" style="font(.callout).monospaced().bold().foregroundStyle(.purple)">system</Text>
                    </LabeledContent>
                </VStack>
            </HStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 5: Indicators & States (/indicators)

    public static let tvIndicatorsVML: String = """
    <ScrollView>
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Indicators &amp; States</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">Determinate and indeterminate ProgressView controls alongside native ContentUnavailableView empty states.</Text>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <HStack>
                        <Text style="font(.headline)">Asset Synchronization</Text>
                        <Spacer />
                        <Text id="ind-progress-label" style="font(.title3).bold().monospacedDigit().foregroundStyle(.blue)">65%</Text>
                    </HStack>

                    <ProgressView id="ind-progress" value="0.65" total="1.0" style="progressViewStyle(.linear).tint(.blue)" />

                    <HStack spacing="28">
                        <Button id="btn-prog-minus" style="buttonStyle(.bordered)">
                            <Text>-15%</Text>
                        </Button>
                        <Button id="btn-prog-plus" style="buttonStyle(.borderedProminent)">
                            <Text>+15%</Text>
                        </Button>
                        <Button id="btn-prog-complete" style="buttonStyle(.bordered)">
                            <Text>100%</Text>
                        </Button>
                    </HStack>
                </VStack>

                <VStack alignment="center" spacing="20" style="padding(36).frame(width: 360, alignment: .center).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <ProgressView style="progressViewStyle(.circular)" />
                    <Text style="font(.headline).multilineTextAlignment(.center)">Indeterminate</Text>
                    <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Circular activity spinner styled with progressViewStyle(.circular)</Text>
                </VStack>
            </HStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text style="font(.headline)">Search Empty State</Text>
                    <ContentUnavailableView search="quantum widgets" style="frame(maxWidth: .infinity, minHeight: 280)" />
                </VStack>

                <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text style="font(.headline)">Custom Offline State</Text>
                    <ContentUnavailableView systemImage="wifi.slash" description="Unable to reach the live server. Check your connection and try again." style="frame(maxWidth: .infinity, minHeight: 280)">
                        <Text>You Are Offline</Text>
                        <VStack spacing="24" template="actions">
                            <Button id="btn-ind-retry" style="buttonStyle(.borderedProminent)">
                                <Label systemImage="arrow.clockwise">
                                    <Text>Retry Connection</Text>
                                </Label>
                            </Button>
                            <Text id="ind-retry-status" style="font(.callout).monospaced().foregroundStyle(.secondary)">Idle - 0 retries</Text>
                        </VStack>
                    </ContentUnavailableView>
                </VStack>
            </HStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 6: Layout, Stacks, Grids & Adaptive (/layout)

    public static let tvLayoutAndGridsVML: String = """
    <ScrollView id="layout-scroll">
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Stacks, Grids &amp; Adaptive Layout</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">Widescreen SwiftUI containers built for 1080p living-room canvases using ZStack, ViewThatFits, Grid, LazyVGrid, and LazyHStack.</Text>
            </VStack>

            <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                <HStack spacing="16">
                    <Label systemImage="square.stack.3d.up.fill" style="font(.headline).foregroundStyle(.blue)">
                        <Text>HStack, VStack &amp; ZStack Hero</Text>
                    </Label>
                    <Spacer />
                    <Text style="font(.caption).bold().foregroundStyle(.blue).padding(.horizontal, 16).padding(.vertical, 8).background(.blue.opacity(0.18), in: .capsule)">Layered</Text>
                </HStack>

                <HStack alignment="center" spacing="28">
                    <ZStack alignment="bottomTrailing">
                        <RoundedRectangle cornerRadius="22" cornerStyle="continuous" style="fill(.linearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 92, height: 92)" />
                        <Image systemName="sparkles" style="font(.title3).foregroundStyle(.white).frame(width: 92, height: 92)" />
                        <Circle style="fill(.green).frame(width: 22, height: 22)" />
                    </ZStack>
                    <VStack alignment="leading" spacing="6">
                        <Text style="font(.headline)">Fyre Layout Engine</Text>
                        <Text style="font(.callout).foregroundStyle(.secondary)">ZStack badge overlay paired with widescreen HStack and Spacer distribution.</Text>
                    </VStack>
                    <Spacer />
                    <Text style="font(.caption).bold().foregroundStyle(.green).padding(.horizontal, 18).padding(.vertical, 8).background(.green.opacity(0.18), in: .capsule)">Live</Text>
                </HStack>

                <Divider />

                <HStack spacing="24">
                    <VStack alignment="leading" spacing="6" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))">
                        <Text style="font(.callout).bold().foregroundStyle(.blue)">Leading</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Aligned start</Text>
                    </VStack>
                    <VStack alignment="center" spacing="6" style="padding(24).frame(maxWidth: .infinity).background(.mint.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))">
                        <Text style="font(.callout).bold().foregroundStyle(.mint)">Center</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Balanced axis</Text>
                    </VStack>
                    <VStack alignment="trailing" spacing="6" style="padding(24).frame(maxWidth: .infinity, alignment: .trailing).background(.purple.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))">
                        <Text style="font(.callout).bold().foregroundStyle(.purple)">Trailing</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Aligned end</Text>
                    </VStack>
                </HStack>
            </VStack>

            <VStack id="layout-view-that-fits" alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                <VStack alignment="leading" spacing="6">
                    <Label systemImage="arrow.left.and.right.square.fill" style="font(.headline).foregroundStyle(.indigo)">
                        <Text>ViewThatFits Adaptive Banner</Text>
                    </Label>
                    <Text style="font(.callout).foregroundStyle(.secondary)">Automatically selects the horizontal pill bar across wide TV viewports and falls back vertically when constrained.</Text>
                </VStack>

                <ViewThatFits axes="horizontal">
                    <HStack spacing="24" style="fixedSize(horizontal: true, vertical: false)">
                        <Label systemImage="checkmark.seal.fill" style="font(.callout).bold().foregroundStyle(.green).padding(.horizontal, 24).padding(.vertical, 14).background(.green.opacity(0.18), in: .capsule)">
                            <Text>Layout Engine Ready</Text>
                        </Label>
                        <Label systemImage="rectangle.split.3x1.fill" style="font(.callout).bold().foregroundStyle(.blue).padding(.horizontal, 24).padding(.vertical, 14).background(.blue.opacity(0.18), in: .capsule)">
                            <Text>Widescreen Mode</Text>
                        </Label>
                        <Label systemImage="sparkles" style="font(.callout).bold().foregroundStyle(.purple).padding(.horizontal, 24).padding(.vertical, 14).background(.purple.opacity(0.18), in: .capsule)">
                            <Text>Adaptive Fit Active</Text>
                        </Label>
                    </HStack>

                    <VStack alignment="leading" spacing="16" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <HStack spacing="16" style="padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).background(.green.opacity(0.18), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="checkmark.seal.fill" style="foregroundStyle(.green)" />
                            <Text style="font(.callout).bold().foregroundStyle(.green)">Layout Engine Ready</Text>
                        </HStack>
                        <HStack spacing="16" style="padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).background(.blue.opacity(0.18), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="rectangle.split.1x2.fill" style="foregroundStyle(.blue)" />
                            <Text style="font(.callout).bold().foregroundStyle(.blue)">Stacked Fallback Mode</Text>
                        </HStack>
                        <HStack spacing="16" style="padding(.horizontal, 24).padding(.vertical, 14).frame(maxWidth: .infinity, alignment: .leading).background(.purple.opacity(0.18), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="sparkles" style="foregroundStyle(.purple)" />
                            <Text style="font(.callout).bold().foregroundStyle(.purple)">Adaptive Fit Active</Text>
                        </HStack>
                    </VStack>
                </ViewThatFits>
            </VStack>

            <VStack id="layout-grid" alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                <Label systemImage="tablecells.fill" style="font(.headline).foregroundStyle(.teal)">
                    <Text>2D Grid &amp; Spanning Cells</Text>
                </Label>

                <Grid alignment="leading" horizontalSpacing="36" verticalSpacing="18">
                    <GridRow>
                        <HStack spacing="14" style="padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).background(.teal.opacity(0.18), in: .rect(cornerRadius: 16, style: .continuous)).gridCellColumns(2)">
                            <Image systemName="cpu.fill" style="font(.callout).foregroundStyle(.teal)" />
                            <Text style="font(.callout).bold().foregroundStyle(.teal)">Render Pipeline Stages (Spans 2 Columns)</Text>
                        </HStack>
                    </GridRow>
                    <GridRow>
                        <Text style="font(.callout).bold()">Parse</Text>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Strict XML parsed into FyreNode tree</Text>
                    </GridRow>
                    <Divider />
                    <GridRow>
                        <Text style="font(.callout).bold()">Resolve</Text>
                        <Text style="font(.callout).foregroundStyle(.secondary)">O(1) LRU ModifierParser cache lookup</Text>
                    </GridRow>
                    <Divider />
                    <GridRow>
                        <Text style="font(.callout).bold()">Commit</Text>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Atomic @Observable RenderOp diffs</Text>
                    </GridRow>
                    <GridRow>
                        <Text style="font(.caption).foregroundStyle(.secondary).padding(.top, 6).gridCellColumns(2)">Footer row spanning both columns via gridCellColumns(2).</Text>
                    </GridRow>
                </Grid>
            </VStack>

            <VStack id="layout-lazy-vgrid" alignment="leading" spacing="24">
                <Label systemImage="square.grid.2x2.fill" style="font(.headline).foregroundStyle(.mint)">
                    <Text>Adaptive LazyVGrid (adaptive 220 pt)</Text>
                </Label>

                <LazyVGrid columns="adaptive(220)" spacing="28">
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="square.stack.3d.up.fill" style="font(.title3).foregroundStyle(.blue)" />
                        <Text style="font(.headline)">Stacks</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">H, V &amp; Z axes</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="square.grid.2x2.fill" style="font(.title3).foregroundStyle(.mint)" />
                        <Text style="font(.headline)">Grids</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">2D &amp; lazy tracks</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="arrow.left.and.right.square.fill" style="font(.title3).foregroundStyle(.indigo)" />
                        <Text style="font(.headline)">Adaptive</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">ViewThatFits</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="scroll.fill" style="font(.title3).foregroundStyle(.orange)" />
                        <Text style="font(.headline)">Scroll</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Live geometry</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="sparkles.rectangle.stack.fill" style="font(.title3).foregroundStyle(.purple)" />
                        <Text style="font(.headline)">Materials</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">System glass</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="star.square.on.square.fill" style="font(.title3).foregroundStyle(.pink)" />
                        <Text style="font(.headline)">Symbols</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">SF vector icons</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>

            <VStack id="layout-carousel" alignment="leading" spacing="24">
                <Label systemImage="rectangle.trailinghalf.inset.filled.arrow.trailing" style="font(.headline).foregroundStyle(.orange)">
                    <Text>Horizontal LazyHStack Shelf</Text>
                </Label>

                <ScrollView axes="horizontal" showsIndicators="false">
                    <LazyHStack spacing="28">
                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="1.circle.fill" style="font(.title3).foregroundStyle(.blue)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 1</Text>
                            </HStack>
                            <Text style="font(.headline)">VStack</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Vertical column with focus-safe spacing.</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="2.circle.fill" style="font(.title3).foregroundStyle(.mint)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 2</Text>
                            </HStack>
                            <Text style="font(.headline)">HStack</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Panoramic row with aligned columns.</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="3.circle.fill" style="font(.title3).foregroundStyle(.indigo)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 3</Text>
                            </HStack>
                            <Text style="font(.headline)">ZStack</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Depth-layered cards and status overlays.</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="4.circle.fill" style="font(.title3).foregroundStyle(.teal)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 4</Text>
                            </HStack>
                            <Text style="font(.headline)">Grid</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Synchronized rows and spanning headers.</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="5.circle.fill" style="font(.title3).foregroundStyle(.orange)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 5</Text>
                            </HStack>
                            <Text style="font(.headline)">LazyVGrid</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">On-demand tiles with adaptive tracks.</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 280, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                            <HStack>
                                <Image systemName="6.circle.fill" style="font(.title3).foregroundStyle(.pink)" />
                                <Spacer />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Card 6</Text>
                            </HStack>
                            <Text style="font(.headline)">ViewThatFits</Text>
                            <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(2)">Automatic viewport layout switching.</Text>
                        </VStack>
                    </LazyHStack>
                </ScrollView>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 7: Collections & Catalog (/collections)

    private struct TVCollectionCatalogItem {
        let id: String
        let component: String
        let platform: String
        let status: String
        let filterKey: String
        let symbol: String
        let badge: String
        let statusColor: String
    }

    private static let tvCollectionCatalog: [TVCollectionCatalogItem] = [
        TVCollectionCatalogItem(
            id: "row-layout",
            component: "Stacks & Grids",
            platform: "iOS / macOS / tvOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "square.grid.2x2.fill",
            badge: "Ready",
            statusColor: "green"
        ),
        TVCollectionCatalogItem(
            id: "row-collections",
            component: "Collections & Filter",
            platform: "iOS / macOS / tvOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "list.bullet.indent",
            badge: "Live",
            statusColor: "green"
        ),
        TVCollectionCatalogItem(
            id: "row-table",
            component: "Structured Grids",
            platform: "iOS / macOS / tvOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "tablecells.fill",
            badge: "2 cols",
            statusColor: "green"
        ),
        TVCollectionCatalogItem(
            id: "row-symbols",
            component: "Shapes & SF Symbols",
            platform: "iOS / macOS / tvOS",
            status: "Shipped",
            filterKey: "shipped",
            symbol: "sparkles",
            badge: "6 shapes",
            statusColor: "green"
        ),
        TVCollectionCatalogItem(
            id: "row-charts",
            component: "Swift Charts Bridge",
            platform: "iOS / macOS / tvOS",
            status: "Up Next",
            filterKey: "next",
            symbol: "chart.xyaxis.line",
            badge: "Next",
            statusColor: "orange"
        ),
        TVCollectionCatalogItem(
            id: "row-shaders",
            component: "Metal Shader Effects",
            platform: "iOS / macOS / tvOS",
            status: "Up Next",
            filterKey: "next",
            symbol: "wand.and.stars",
            badge: "Planned",
            statusColor: "orange"
        ),
    ]

    /// Shared card container style for tvOS Collections items so live selection diffs stay in sync with initial VML.
    public static func tvCollectionCardStyle(isSelected: Bool) -> String {
        let cardBackground = isSelected ? ".blue.opacity(0.24)" : ".ultraThinMaterial"
        return "padding(28).frame(maxWidth: .infinity, alignment: .leading).background(\(cardBackground), in: .rect(cornerRadius: 24, style: .continuous))"
    }

    /// Default initial state for the tvOS Collections showcase screen.
    public static let tvCollectionsVML: String = tvCollectionsVML(filter: "all", selectedRow: nil)

    /// Builds the tvOS Collections showcase VML filtered by `"all"`, `"shipped"`, or `"next"`
    /// and reflecting an optional `selectedRow` identifier.
    public static func tvCollectionsVML(filter: String, selectedRow: String?) -> String {
        let normalizedFilter: String
        switch filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "shipped":
            normalizedFilter = "shipped"
        case "next", "up next", "upnext":
            normalizedFilter = "next"
        default:
            normalizedFilter = "all"
        }

        let filteredItems: [TVCollectionCatalogItem]
        if normalizedFilter == "all" {
            filteredItems = tvCollectionCatalog
        } else {
            filteredItems = tvCollectionCatalog.filter { $0.filterKey == normalizedFilter }
        }

        let allStyle = normalizedFilter == "all"
            ? "buttonStyle(.borderedProminent)"
            : "buttonStyle(.bordered)"
        let shippedStyle = normalizedFilter == "shipped"
            ? "buttonStyle(.borderedProminent)"
            : "buttonStyle(.bordered)"
        let nextStyle = normalizedFilter == "next"
            ? "buttonStyle(.borderedProminent)"
            : "buttonStyle(.bordered)"

        let sectionHeader: String
        switch normalizedFilter {
        case "shipped":
            sectionHeader = "Shipped Components (\(filteredItems.count))"
        case "next":
            sectionHeader = "Up Next Roadmap (\(filteredItems.count))"
        default:
            sectionHeader = "All Components (\(filteredItems.count))"
        }

        let cleanSelectedRow = selectedRow?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeSelection = (cleanSelectedRow?.isEmpty == false) ? cleanSelectedRow : nil
        let selectionReadout = activeSelection.map { "Selected: \(tvXMLEscape($0))" } ?? "Selected: None"

        let catalogCardsXML = filteredItems.map { item in
            let title = tvXMLEscape(item.component)
            let platform = tvXMLEscape(item.platform)
            let status = tvXMLEscape(item.status)
            let badge = tvXMLEscape(item.badge)
            let cardStyle = tvCollectionCardStyle(isSelected: item.id == activeSelection)
            return """
                                <Button id="btn-tv-col-select-\(item.id)" style="buttonStyle(.plain)">
                                    <VStack id="col-card-\(item.id)" alignment="leading" spacing="16" style="\(cardStyle)">
                                        <HStack spacing="12">
                                            <Image systemName="\(item.symbol)" style="font(.title3).foregroundStyle(.\(item.statusColor))" />
                                            <Spacer />
                                            <Text style="font(.caption).bold().foregroundStyle(.\(item.statusColor)).padding(.horizontal, 14).padding(.vertical, 6).background(.\(item.statusColor).opacity(0.18), in: .capsule)">\(status)</Text>
                                        </HStack>
                                        <Text style="font(.headline)">\(title)</Text>
                                        <HStack>
                                            <Text style="font(.caption).foregroundStyle(.secondary)">\(platform)</Text>
                                            <Spacer />
                                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">\(badge)</Text>
                                        </HStack>
                                    </VStack>
                                </Button>
            """
        }.joined(separator: "\n")

        return """
        <ScrollView id="collections-scroll">
            <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.title2).bold()">Collections &amp; Component Catalog</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">Live-filtered widescreen component catalog paired with Fyre runtime architecture metadata.</Text>
                </VStack>

                <HStack spacing="28" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Button id="btn-col-filter-all" style="\(allStyle)">
                        <Text>All</Text>
                    </Button>
                    <Button id="btn-col-filter-shipped" style="\(shippedStyle)">
                        <Text>Shipped</Text>
                    </Button>
                    <Button id="btn-col-filter-next" style="\(nextStyle)">
                        <Text>Up Next</Text>
                    </Button>
                    <Spacer />
                    <Text id="col-filter-count" style="font(.callout).monospacedDigit().foregroundStyle(.secondary)">\(filteredItems.count) shown</Text>
                </HStack>

                <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                    <VStack alignment="leading" spacing="24" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                        <HStack>
                            <Text style="font(.headline)">\(tvXMLEscape(sectionHeader))</Text>
                            <Spacer />
                            <Text id="col-table-selection" style="font(.caption).monospaced().foregroundStyle(.blue).padding(.horizontal, 16).padding(.vertical, 6).background(.blue.opacity(0.16), in: .capsule)">\(selectionReadout)</Text>
                        </HStack>

                        <LazyVGrid columns="flexible, flexible" spacing="28">
        \(catalogCardsXML)
                        </LazyVGrid>
                    </VStack>

                    <VStack alignment="leading" spacing="24" style="padding(36).frame(width: 400, alignment: .topLeading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Architecture Layers</Text>
                        <Divider />
                        <VStack alignment="leading" spacing="18" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <VStack alignment="leading" spacing="6">
                                <Label systemImage="arrow.triangle.branch" style="font(.callout).bold()">
                                    <Text>Diff Transport</Text>
                                </Label>
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">FyreBridge RenderOp</Text>
                            </VStack>
                            <Divider />
                            <VStack alignment="leading" spacing="6">
                                <Label systemImage="shippingbox.fill" style="font(.callout).bold()">
                                    <Text>View Registry</Text>
                                </Label>
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">FyreElementRegistry</Text>
                            </VStack>
                            <Divider />
                            <VStack alignment="leading" spacing="6">
                                <Label systemImage="bolt.shield.fill" style="font(.callout).bold()">
                                    <Text>Style Pipeline</Text>
                                </Label>
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">LRU ModifierParser</Text>
                            </VStack>
                            <Divider />
                            <VStack alignment="leading" spacing="6">
                                <Label systemImage="tv.fill" style="font(.callout).bold().foregroundStyle(.blue)">
                                    <Text>tvOS Focus Layout</Text>
                                </Label>
                                <Text style="font(.caption).foregroundStyle(.secondary)">28 pt+ halo spacing across all interactive controls.</Text>
                            </VStack>
                        </VStack>
                    </VStack>
                </HStack>
            </VStack>
        </ScrollView>
        """
    }

    // MARK: - Screen 8: Shapes, Colors & Effects (/graphics)

    public static let tvGraphicsAndEffectsVML: String = """
    <ScrollView id="graphics-scroll">
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Shapes, Colors &amp; Effects</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">All six SwiftUI vector shapes, Siri Remote trim &amp; transform controls, wide-gamut colors, and frosted system materials.</Text>
            </VStack>

            <VStack alignment="leading" spacing="24">
                <Label systemImage="square.on.circle.fill" style="font(.headline).foregroundStyle(.pink)">
                    <Text>Built-in Shape Primitives</Text>
                </Label>

                <LazyVGrid columns="flexible, flexible, flexible" spacing="28">
                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <Circle style="fill(.blue).frame(width: 72, height: 72)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">Circle</Text>
                    </VStack>

                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <Capsule cornerStyle="continuous" style="fill(.mint).frame(width: 112, height: 48)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">Capsule</Text>
                    </VStack>

                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <Ellipse style="stroke(.purple, lineWidth: 6).frame(width: 108, height: 62)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">Ellipse</Text>
                    </VStack>

                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <Rectangle style="fill(.orange).frame(width: 72, height: 72)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">Rectangle</Text>
                    </VStack>

                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <RoundedRectangle cornerRadius="18" cornerStyle="continuous" style="fill(.linearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 84, height: 72)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">RoundedRect</Text>
                    </VStack>

                    <VStack spacing="16" style="padding(28).frame(maxWidth: .infinity, minHeight: 168).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <ZStack style="frame(height: 80)">
                            <UnevenRoundedRectangle topLeadingRadius="28" bottomTrailingRadius="28" topTrailingRadius="6" bottomLeadingRadius="6" cornerStyle="continuous" style="stroke(.indigo, lineWidth: 6).frame(width: 84, height: 72)" />
                        </ZStack>
                        <Text style="font(.callout).bold().lineLimit(1).minimumScaleFactor(0.85)">UnevenRect</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="center" spacing="28" style="padding(36).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <HStack style="frame(maxWidth: .infinity, alignment: .leading)">
                        <Label systemImage="circle.dashed" style="font(.headline).foregroundStyle(.blue)">
                            <Text style="lineLimit(1).minimumScaleFactor(0.85)">Trim Progress Ring</Text>
                        </Label>
                        <Spacer />
                    </HStack>

                    <ZStack style="padding(.vertical, 12)">
                        <Circle style="stroke(.gray.opacity(0.24), lineWidth: 14).frame(width: 160, height: 160)" />
                        <Circle id="gfx-trim-ring" style="trim(from: 0, to: 0.72).stroke(.blue, lineWidth: 14).rotationEffect(.degrees(-90)).frame(width: 160, height: 160)" />
                        <Text id="gfx-trim-label" style="font(.title3).bold().monospacedDigit()">72%</Text>
                    </ZStack>

                    <HStack spacing="28">
                        <Button id="btn-tv-trim-minus" style="buttonStyle(.bordered)">
                            <Label systemImage="minus">
                                <Text>-15%</Text>
                            </Label>
                        </Button>
                        <Button id="btn-tv-trim-plus" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="plus">
                                <Text>+15%</Text>
                            </Label>
                        </Button>
                    </HStack>
                </VStack>

                <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <HStack style="frame(maxWidth: .infinity)">
                        <Label systemImage="wand.and.stars" style="font(.headline).foregroundStyle(.purple)">
                            <Text style="lineLimit(1).minimumScaleFactor(0.85)">Live Effects</Text>
                        </Label>
                        <Spacer />
                        <Button id="btn-gfx-reset" style="buttonStyle(.bordered)">
                            <Label systemImage="arrow.counterclockwise">
                                <Text>Reset</Text>
                            </Label>
                        </Button>
                    </HStack>

                    <ZStack style="frame(maxWidth: .infinity, minHeight: 200).padding(.vertical, 8)">
                        <VStack id="gfx-fx-card" spacing="10" style="padding(28).frame(maxWidth: 340).background(.linearGradient(colors: [.indigo, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 24, style: .continuous)).foregroundStyle(.white).rotationEffect(.degrees(0)).opacity(1.0).blur(radius: 0)">
                            <Image systemName="sparkles" style="font(.title3).foregroundStyle(.white)" />
                            <Text style="font(.headline).foregroundStyle(.white)">Live Effect Preview</Text>
                            <Text style="font(.caption).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)">Step rotation, opacity &amp; blur below.</Text>
                        </VStack>
                    </ZStack>

                    <HStack spacing="24" style="frame(maxWidth: .infinity)">
                        <VStack alignment="leading" spacing="4" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).foregroundStyle(.secondary)">Rotation</Text>
                            <Text id="gfx-rotation-val" style="font(.callout).bold().monospacedDigit()">0°</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).foregroundStyle(.secondary)">Opacity</Text>
                            <Text id="gfx-opacity-val" style="font(.callout).bold().monospacedDigit()">100%</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).foregroundStyle(.secondary)">Blur</Text>
                            <Text id="gfx-blur-val" style="font(.callout).bold().monospacedDigit()">0.0 pt</Text>
                        </VStack>
                    </HStack>

                    <VStack alignment="leading" spacing="28">
                        <HStack spacing="28">
                            <Button id="btn-tv-rot-minus" style="buttonStyle(.bordered)">
                                <Label systemImage="rotate.left">
                                    <Text>-30°</Text>
                                </Label>
                            </Button>
                            <Button id="btn-tv-rot-plus" style="buttonStyle(.bordered)">
                                <Label systemImage="rotate.right">
                                    <Text>+30°</Text>
                                </Label>
                            </Button>
                        </HStack>

                        <HStack spacing="28">
                            <Button id="btn-tv-opacity-cycle" style="buttonStyle(.bordered)">
                                <Text>Cycle Opacity</Text>
                            </Button>
                            <Button id="btn-tv-blur-cycle" style="buttonStyle(.bordered)">
                                <Text>Cycle Blur</Text>
                            </Button>
                        </HStack>
                    </VStack>
                </VStack>
            </HStack>

            <VStack alignment="leading" spacing="24">
                <Label systemImage="paintpalette.fill" style="font(.headline).foregroundStyle(.orange)">
                    <Text>Color Swatches</Text>
                </Label>

                <LazyVGrid columns="flexible, flexible, flexible" spacing="28">
                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color name="blue" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">System Blue</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Named</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color name="mint" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">System Mint</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Named</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color name="#FF6B6B" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">#FF6B6B</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">CSS Hex</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color red="0.18" green="0.62" blue="0.96" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">sRGB</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">0.18, 0.62, 0.96</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color hue="0.78" saturation="0.72" brightness="0.92" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">HSB Model</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">H 0.78 S 0.72</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                        <Color red="0.98" green="0.45" blue="0.15" colorSpace="displayP3" style="frame(height: 64).clipShape(.rect(cornerRadius: 14, style: .continuous))" />
                        <Text style="font(.callout).bold()">Display P3</Text>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Wide Gamut</Text>
                    </VStack>
                </LazyVGrid>
            </VStack>

            <VStack alignment="leading" spacing="24">
                <Label systemImage="sparkles.rectangle.stack.fill" style="font(.headline).foregroundStyle(.cyan)">
                    <Text>System Materials</Text>
                </Label>

                <ZStack style="clipShape(.rect(cornerRadius: 28, style: .continuous))">
                    <RoundedRectangle cornerRadius="28" cornerStyle="continuous" style="fill(.linearGradient(colors: [.blue, .purple, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))" />
                    <HStack spacing="60">
                        <Circle style="fill(.cyan.opacity(0.75)).frame(width: 120, height: 120)" />
                        <Circle style="fill(.yellow.opacity(0.8)).frame(width: 140, height: 140)" />
                        <Circle style="fill(.mint.opacity(0.75)).frame(width: 116, height: 116)" />
                    </HStack>
                    <HStack spacing="24" style="padding(28)">
                        <VStack spacing="8" style="padding(24).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                            <Text style="font(.callout).bold()">Ultra Thin</Text>
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.ultraThinMaterial</Text>
                        </VStack>
                        <VStack spacing="8" style="padding(24).frame(maxWidth: .infinity).background(.thinMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                            <Text style="font(.callout).bold()">Thin</Text>
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.thinMaterial</Text>
                        </VStack>
                        <VStack spacing="8" style="padding(24).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                            <Text style="font(.callout).bold()">Regular</Text>
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.regularMaterial</Text>
                        </VStack>
                        <VStack spacing="8" style="padding(24).frame(maxWidth: .infinity).background(.thickMaterial, in: .rect(cornerRadius: 22, style: .continuous)).focusable(true)">
                            <Text style="font(.callout).bold()">Thick</Text>
                            <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.thickMaterial</Text>
                        </VStack>
                    </HStack>
                </ZStack>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 9: Images & SF Symbols (/media)

    public static let tvImagesAndSymbolsVML: String = """
    <ScrollView id="media-scroll">
        <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title2).bold()">Images &amp; SF Symbols</Text>
                <Text style="font(.callout).foregroundStyle(.secondary)">SF Symbol rendering modes, interactive variable-value modulation, variants, scales, and AsyncImage phase templates.</Text>
            </VStack>

            <VStack alignment="leading" spacing="24">
                <Label systemImage="paintpalette.fill" style="font(.headline).foregroundStyle(.orange)">
                    <Text>SF Symbol Rendering Modes</Text>
                </Label>

                <HStack spacing="28" style="frame(maxWidth: .infinity)">
                    <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title2).symbolRenderingMode(.monochrome).foregroundStyle(.blue)" />
                        <Text style="font(.callout).bold()">Monochrome</Text>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.monochrome</Text>
                    </VStack>

                    <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.indigo)" />
                        <Text style="font(.callout).bold()">Hierarchical</Text>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.hierarchical</Text>
                    </VStack>

                    <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title2).symbolRenderingMode(.palette).foregroundStyle(.blue, .orange, .cyan)" />
                        <Text style="font(.callout).bold()">Palette</Text>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.palette</Text>
                    </VStack>

                    <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity).background(.ultraThinMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Image systemName="cloud.sun.rain.fill" style="font(.title2).symbolRenderingMode(.multicolor)" />
                        <Text style="font(.callout).bold()">Multicolor</Text>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.multicolor</Text>
                    </VStack>
                </HStack>
            </VStack>

            <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <HStack style="frame(maxWidth: .infinity)">
                    <Label systemImage="waveform" style="font(.headline).foregroundStyle(.green)">
                        <Text>Interactive Variable-Value Symbols</Text>
                    </Label>
                    <Spacer />
                    <Text id="media-var-label" style="font(.title3).bold().monospacedDigit().foregroundStyle(.blue)">65%</Text>
                </HStack>

                <HStack spacing="28" style="frame(maxWidth: .infinity)">
                    <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.blue.opacity(0.14), in: .rect(cornerRadius: 22, style: .continuous))">
                        <Image id="media-sym-wifi" systemName="wifi" variableValue="0.65" style="font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.blue)" />
                        <Text style="font(.callout).foregroundStyle(.secondary)">Wi-Fi</Text>
                    </VStack>

                    <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.green.opacity(0.14), in: .rect(cornerRadius: 22, style: .continuous))">
                        <Image id="media-sym-speaker" systemName="speaker.wave.3.fill" variableValue="0.65" style="font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.green)" />
                        <Text style="font(.callout).foregroundStyle(.secondary)">Audio</Text>
                    </VStack>

                    <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.orange.opacity(0.14), in: .rect(cornerRadius: 22, style: .continuous))">
                        <Image id="media-sym-chart" systemName="chart.bar.fill" variableValue="0.65" style="font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.orange)" />
                        <Text style="font(.callout).foregroundStyle(.secondary)">Signal</Text>
                    </VStack>

                    <VStack spacing="12" style="padding(24).frame(maxWidth: .infinity).background(.purple.opacity(0.14), in: .rect(cornerRadius: 22, style: .continuous))">
                        <Image id="media-sym-cellular" systemName="cellularbars" variableValue="0.65" style="font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.purple)" />
                        <Text style="font(.callout).foregroundStyle(.secondary)">Cellular</Text>
                    </VStack>
                </HStack>

                <HStack spacing="28">
                    <Button id="btn-tv-var-minus" style="buttonStyle(.bordered)">
                        <Label systemImage="minus">
                            <Text>-20%</Text>
                        </Label>
                    </Button>
                    <Button id="btn-tv-var-plus" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="plus">
                            <Text>+20%</Text>
                        </Label>
                    </Button>
                </HStack>
            </VStack>

            <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                <VStack alignment="leading" spacing="20" style="padding(32).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                    <Text style="font(.headline)">Symbol Variants</Text>
                    <HStack spacing="20">
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.orange.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="star" style="font(.title3).symbolVariant(.fill).foregroundStyle(.orange)" />
                            <Text style="font(.caption).bold()">.fill</Text>
                        </VStack>
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.blue.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="star" style="font(.title3).symbolVariant(.circle).foregroundStyle(.blue)" />
                            <Text style="font(.caption).bold()">.circle</Text>
                        </VStack>
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.purple.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="star" style="font(.title3).symbolVariant(.square).foregroundStyle(.purple)" />
                            <Text style="font(.caption).bold()">.square</Text>
                        </VStack>
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.pink.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="bell" style="font(.title3).symbolVariant(.slash).foregroundStyle(.pink)" />
                            <Text style="font(.caption).bold()">.slash</Text>
                        </VStack>
                    </HStack>
                </VStack>

                <VStack alignment="leading" spacing="20" style="padding(32).frame(width: 460, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                    <Text style="font(.headline)">Image Scales</Text>
                    <HStack spacing="20">
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.teal.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="sparkles" style="font(.title3).imageScale(.small).foregroundStyle(.teal)" />
                            <Text style="font(.caption).bold()">.small</Text>
                        </VStack>
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.teal.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="sparkles" style="font(.title3).imageScale(.medium).foregroundStyle(.teal)" />
                            <Text style="font(.caption).bold()">.medium</Text>
                        </VStack>
                        <VStack spacing="10" style="padding(20).frame(maxWidth: .infinity).background(.teal.opacity(0.14), in: .rect(cornerRadius: 18, style: .continuous))">
                            <Image systemName="sparkles" style="font(.title3).imageScale(.large).foregroundStyle(.teal)" />
                            <Text style="font(.caption).bold()">.large</Text>
                        </VStack>
                    </HStack>
                </VStack>
            </HStack>

            <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <HStack style="frame(maxWidth: .infinity)">
                    <Label systemImage="photo.on.rectangle.angled" style="font(.headline).foregroundStyle(.indigo)">
                        <Text>AsyncImage Phase Templates</Text>
                    </Label>
                    <Spacer />
                    <Button id="btn-media-load-async" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="arrow.down.circle">
                            <Text id="btn-media-load-async-label">Load Image</Text>
                        </Label>
                    </Button>
                </HStack>

                <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity)">
                    <VStack spacing="18" style="padding(28).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Text style="font(.callout).bold().foregroundStyle(.secondary)">phase.empty &amp; phase.success</Text>
                        <AsyncImage id="media-async-live" url="">
                            <VStack template="phase.empty" spacing="12" style="frame(width: 340, height: 190).background(.blue.opacity(0.14), in: .rect(cornerRadius: 20, style: .continuous))">
                                <ProgressView />
                                <Text style="font(.caption).foregroundStyle(.secondary)">Waiting for URL...</Text>
                            </VStack>
                            <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 340, height: 190).clipShape(.rect(cornerRadius: 20, style: .continuous))" />
                            <VStack template="phase.failure" spacing="12" style="padding(16).frame(width: 340, height: 190).background(.orange.opacity(0.16), in: .rect(cornerRadius: 20, style: .continuous))">
                                <Image systemName="wifi.exclamationmark" style="font(.title3).foregroundStyle(.orange)" />
                                <Text style="font(.callout).bold().foregroundStyle(.orange)">Offline Fallback</Text>
                            </VStack>
                        </AsyncImage>
                    </VStack>

                    <VStack spacing="18" style="padding(28).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous)).focusable(true)">
                        <Text style="font(.callout).bold().foregroundStyle(.secondary)">phase.failure Fallback</Text>
                        <AsyncImage id="media-async-fallback" url="https://127.0.0.1:1/fyre-demo-fallback.png">
                            <VStack template="phase.empty" spacing="12" style="frame(width: 340, height: 190).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                <ProgressView />
                            </VStack>
                            <AsyncImage template="phase.success" image="true" style="resizable().scaledToFill().frame(width: 340, height: 190).clipShape(.rect(cornerRadius: 20, style: .continuous))" />
                            <VStack template="phase.failure" spacing="12" style="padding(16).frame(width: 340, height: 190).background(.red.opacity(0.16), in: .rect(cornerRadius: 20, style: .continuous))">
                                <Image systemName="photo.badge.exclamationmark" style="font(.title3).foregroundStyle(.red)" />
                                <Text style="font(.callout).bold().foregroundStyle(.red)">Graceful Fallback</Text>
                            </VStack>
                        </AsyncImage>
                    </VStack>
                </HStack>
            </VStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 10: Navigation & Sheets (/navigation, /detail/1, /detail/2, /navigation/sheet)

    public static let tvNavigationRootVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Navigation &amp; Sheets">
        <ScrollView style='navigationTitle("Navigation &amp; Sheets")'>
            <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.title2).bold()">Navigation &amp; Sheets</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">Engine-coordinated NavigationStack pushes, modal sheets, native dialog bridges, and an embedded TabView.</Text>
                </VStack>

                <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                    <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Push Stack &amp; Modal Sheet</Text>

                        <Button id="btn-nav-detail-1" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="1.circle.fill">
                                <Text>Push Detail Screen #1</Text>
                            </Label>
                        </Button>

                        <Button id="btn-nav-detail-2" style="buttonStyle(.bordered)">
                            <Label systemImage="2.circle.fill">
                                <Text>Jump to Detail Screen #2</Text>
                            </Label>
                        </Button>

                        <Button id="btn-nav-sheet" style="buttonStyle(.bordered)">
                            <Label systemImage="rectangle.bottomhalf.inset.filled">
                                <Text>Present Native Sheet</Text>
                            </Label>
                        </Button>

                        <Text style="font(.caption).foregroundStyle(.secondary)">Frozen snapshots preserve outgoing views during stack transitions.</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="28" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Native Dialog Bridge</Text>

                        <HStack spacing="28">
                            <Button id="btn-dialog-alert" style="buttonStyle(.bordered)">
                                <Label systemImage="exclamationmark.bubble">
                                    <Text style="lineLimit(1).minimumScaleFactor(0.85)">alert()</Text>
                                </Label>
                            </Button>
                            <Button id="btn-dialog-confirm" style="buttonStyle(.bordered)">
                                <Label systemImage="questionmark.circle">
                                    <Text style="lineLimit(1).minimumScaleFactor(0.85)">confirm()</Text>
                                </Label>
                            </Button>
                        </HStack>

                        <Button id="btn-dialog-prompt" style="buttonStyle(.bordered)">
                            <Label systemImage="text.cursor">
                                <Text style="lineLimit(1).minimumScaleFactor(0.85)">prompt()</Text>
                            </Label>
                        </Button>

                        <Divider />

                        <LabeledContent>
                            <Text template="label" style="font(.callout).foregroundStyle(.secondary)">Last Response</Text>
                            <Text id="nav-dialog-status" template="content" style="font(.callout).monospaced().bold().foregroundStyle(.blue)">none</Text>
                        </LabeledContent>
                    </VStack>
                </HStack>

                <VStack alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Text style="font(.headline)">Embedded TabView</Text>
                    <TabView id="nav-inline-tabview" selection="overview" style="frame(height: 280)">
                        <Tab title="Overview" systemImage="star" value="overview">
                            <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)">
                                <Text style="font(.headline)">Overview Tab</Text>
                                <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Selection syncs bidirectionally via FyreControlState.selection.</Text>
                            </VStack>
                        </Tab>
                        <Tab title="History" systemImage="clock" value="history">
                            <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)">
                                <Text style="font(.headline)">History Stack</Text>
                                <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Frozen snapshots preserve outgoing views across NavigationStack pushes.</Text>
                            </VStack>
                        </Tab>
                        <Tab title="Settings" systemImage="gearshape" value="settings">
                            <VStack spacing="14" style="padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)">
                                <Text style="font(.headline)">Tab Settings</Text>
                                <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Embedded TabView composes cleanly inside widescreen tvOS layouts.</Text>
                            </VStack>
                        </Tab>
                    </TabView>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let tvDetail1VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #1">
        <ScrollView style='navigationTitle("Detail #1")'>
            <VStack alignment="center" spacing="40" style="padding(.horizontal, 60).padding(.vertical, 60).frame(maxWidth: .infinity)">
                <VStack alignment="center" spacing="32" style="padding(48).frame(maxWidth: 920).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Image systemName="1.circle.fill" style="font(Font.system(size: 64)).foregroundStyle(.blue)" />
                    <Text style="font(.title2).bold()">Detail Screen #1</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/1 pushed onto NavigationCoordinator. Press Back or the Siri Remote Menu button to animate back smoothly over the frozen root snapshot.</Text>

                    <HStack spacing="32" style="padding(.top, 8)">
                        <Button id="btn-nav-detail-2" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="arrow.right.circle">
                                <Text>Push Detail #2</Text>
                            </Label>
                        </Button>
                        <Button id="btn-nav-sheet" style="buttonStyle(.bordered)">
                            <Text>Open Sheet</Text>
                        </Button>
                        <Button id="btn-nav-back" style="buttonStyle(.bordered)">
                            <Text>Back to Root</Text>
                        </Button>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let tvDetail2VML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Detail #2">
        <ScrollView style='navigationTitle("Detail #2")'>
            <VStack alignment="center" spacing="40" style="padding(.horizontal, 60).padding(.vertical, 60).frame(maxWidth: .infinity)">
                <VStack alignment="center" spacing="32" style="padding(48).frame(maxWidth: 920).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                    <Image systemName="2.circle.fill" style="font(Font.system(size: 64)).foregroundStyle(.indigo)" />
                    <Text style="font(.title2).bold()">Detail Screen #2</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /detail/2 at stack depth 2. Pop one level with Back, or clear the entire stack using presentationHint: .popToRoot.</Text>

                    <HStack spacing="32" style="padding(.top, 8)">
                        <Button id="btn-nav-back" style="buttonStyle(.bordered)">
                            <Text>Back to Detail #1</Text>
                        </Button>
                        <Button id="btn-nav-pop-root" style="buttonStyle(.borderedProminent)">
                            <Text>Pop to Root</Text>
                        </Button>
                    </HStack>
                </VStack>
            </VStack>
        </ScrollView>
    </NavigationStack>
    """

    public static let tvNavigationSheetVML: String = """
    <NavigationStack id="preview-nav" navigationTitle="Modal Sheet">
        <VStack alignment="center" spacing="28" style='padding(56).frame(maxWidth: 920).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).navigationTitle("Modal Sheet")'>
            <Image systemName="rectangle.bottomhalf.inset.filled" style="font(Font.system(size: 64)).foregroundStyle(.teal)" />
            <Text style="font(.title2).bold()">Native Sheet Presentation</Text>
            <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Presented via presentationHint: .sheet on LocalVMLMockHost. Dismissing invokes session.goBack() cleanly.</Text>
            <Button id="btn-nav-dismiss-sheet" style="buttonStyle(.borderedProminent).padding(.top, 8)">
                <Text>Dismiss Sheet</Text>
            </Button>
        </VStack>
    </NavigationStack>
    """

    // MARK: - Screen 11: Resiliency & Diagnostics Lab (/resiliency)

    public static let tvResiliencyLabCleanVML: String = tvResiliencyLabVML(scenario: "clean")

    /// Builds the interactive tvOS Resiliency & Diagnostics Lab document with a side-by-side
    /// live sandbox card reflecting `scenario`.
    ///
    /// Supported scenarios: `"clean"`, `"lowercase"`, `"unknown"`, `"bad-mods"`, `"nan"`, `"throw"`.
    public static func tvResiliencyLabVML(scenario: String) -> String {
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
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;vstack spacing="16"&gt;...&lt;/vstack&gt;</Text>
                                <vstack spacing="16">
                                    <HStack spacing="18" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                        <Image systemName="textformat.abc" style="font(.title3).foregroundStyle(.orange)" />
                                        <VStack alignment="leading" spacing="6">
                                            <Text style="font(.callout).bold()">Recovered Child Inside &lt;vstack&gt;</Text>
                                            <Text style="font(.caption).foregroundStyle(.secondary)">Lowercase tag emitted FYRE-TAG-002 ("Did you mean &lt;VStack&gt;?") and rendered its children safely.</Text>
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
                                    <HStack spacing="18" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                        <Image systemName="sparkles" style="font(.title3).foregroundStyle(.orange)" />
                                        <VStack alignment="leading" spacing="6">
                                            <Text style="font(.callout).bold()">Fallback Child Inside &lt;MagicCarousel&gt;</Text>
                                            <Text style="font(.caption).foregroundStyle(.secondary)">Unregistered tag emitted FYRE-TAG-001 and degraded cleanly to rendering its children.</Text>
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
                                <VStack alignment="leading" spacing="12" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                    <Text id="lab-bad-mods-text" style="fakeMod(1).opacity(bad: true).bold()">Bold text survived fakeMod(1) and opacity(bad: true)!</Text>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Invalid modifiers emitted diagnostics while valid .bold() still applied cleanly.</Text>
                                </VStack>
            """

        case "nan":
            normalizedScenario = "nan"
            badgeLabel = "FYRE-ATTR-001"
            badgeColor = ".indigo"
            sandboxBody = """
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: value="NaN" total="-10" &amp; cornerRadius="NaN"</Text>
                                <VStack alignment="leading" spacing="20" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                    <ProgressView id="lab-nan-progress" value="NaN" total="-10" style="progressViewStyle(.linear).tint(.indigo)" />
                                    <RoundedRectangle cornerRadius="NaN" style="fill(.indigo.opacity(0.28)).frame(height: 36)" />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">NaN values and invalid negative bounds normalized safely to finite fallbacks with zero traps.</Text>
                                </VStack>
            """

        case "throw":
            normalizedScenario = "throw"
            badgeLabel = "FYRE-VIEW-001"
            badgeColor = ".red"
            sandboxBody = """
                                <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">Injected: &lt;SimulatedCrashView&gt; + healthy sibling</Text>
                                <SimulatedCrashView id="lab-simulated-crash">
                                    <HStack spacing="18" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                        <Image systemName="checkmark.shield.fill" style="font(.title3).foregroundStyle(.green)" />
                                        <VStack alignment="leading" spacing="6">
                                            <Text style="font(.callout).bold()">Recovered Child Inside &lt;SimulatedCrashView&gt;</Text>
                                            <Text style="font(.caption).foregroundStyle(.secondary)">Throwing builder emitted FYRE-VIEW-001 and fell back to rendering its children.</Text>
                                        </VStack>
                                    </HStack>
                                </SimulatedCrashView>
                                <HStack spacing="18" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                    <Image systemName="hand.tap.fill" style="font(.title3).foregroundStyle(.blue)" />
                                    <VStack alignment="leading" spacing="6">
                                        <Text style="font(.callout).bold()">Healthy Sibling View</Text>
                                        <Text style="font(.caption).foregroundStyle(.secondary)">Surrounding controls remain live and responsive.</Text>
                                    </VStack>
                                </HStack>
            """

        default:
            normalizedScenario = "clean"
            badgeLabel = "Clean Baseline"
            badgeColor = ".green"
            sandboxBody = """
                                <HStack spacing="18" style="padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 20, style: .continuous))">
                                    <Image systemName="checkmark.seal.fill" style="font(.title3).foregroundStyle(.green)" />
                                    <VStack alignment="leading" spacing="6">
                                        <Text style="font(.callout).bold()">Zero Diagnostics Active</Text>
                                        <Text style="font(.caption).foregroundStyle(.secondary)">Select any fault injector on the left to render adversarial VML side-by-side and inspect live FyreDiagnostics recovery.</Text>
                                    </VStack>
                                </HStack>
            """
        }

        return """
        <ScrollView>
            <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack spacing="16">
                        <Image systemName="shield.checkered" style="font(.title2).foregroundStyle(.red)" />
                        <Text style="font(.title2).bold()">Resiliency &amp; Diagnostics</Text>
                    </HStack>
                    <Text style="font(.callout).foregroundStyle(.secondary)">Browser-grade fault isolation powered by FyreDiagnostics. Inject failure modes on the left and observe live recovery on the right.</Text>
                </VStack>

                <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                    <VStack alignment="leading" spacing="28" style="padding(36).frame(width: 520, alignment: .topLeading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <Text style="font(.headline)">Fault Injection Controls</Text>

                        <Button id="btn-lab-lowercase" style="buttonStyle(.bordered)">
                            <Label systemImage="textformat.abc">
                                <Text>Inject Lowercase Tag</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-unknown" style="buttonStyle(.bordered)">
                            <Label systemImage="questionmark.square.dashed">
                                <Text>Inject Unknown Tag</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-bad-mods" style="buttonStyle(.bordered)">
                            <Label systemImage="wand.and.stars.inverse">
                                <Text>Inject Bad Modifiers</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-nan" style="buttonStyle(.bordered)">
                            <Label systemImage="slider.horizontal.below.rectangle">
                                <Text>Inject NaN &amp; Bad Ranges</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-throw" style="buttonStyle(.bordered)">
                            <Label systemImage="exclamationmark.octagon.fill">
                                <Text>Inject Throwing View</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-missing-route" style="buttonStyle(.bordered)">
                            <Label systemImage="network.slash">
                                <Text>Trigger 404 Navigation</Text>
                            </Label>
                        </Button>

                        <Button id="btn-lab-reset" style="buttonStyle(.borderedProminent)">
                            <Label systemImage="arrow.counterclockwise">
                                <Text>Reset Sandbox</Text>
                            </Label>
                        </Button>
                    </VStack>

                    <VStack id="lab-sandbox-card" alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .topLeading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                        <HStack alignment="center" spacing="16" style="frame(maxWidth: .infinity)">
                            <VStack alignment="leading" spacing="6">
                                <Text style="font(.headline)">Live Sandbox Output</Text>
                                <Text id="lab-sandbox-scenario" style="font(.caption).monospaced().foregroundStyle(.secondary)">scenario: \(normalizedScenario)</Text>
                            </VStack>
                            <Spacer />
                            <Text style="font(.caption).bold().foregroundStyle(\(badgeColor)).padding(.horizontal, 16).padding(.vertical, 8).background(\(badgeColor).opacity(0.18), in: .capsule)">\(badgeLabel)</Text>
                        </HStack>

                        <Divider />

        \(sandboxBody)
                    </VStack>
                </HStack>
            </VStack>
        </ScrollView>
        """
    }

    // MARK: - Screen 12: Live Burst Benchmark (/benchmark)

    public static let tvBenchmarkVML: String = {
        var rows = ""
        rows.reserveCapacity(benchmarkRowCount * 260)

        for pairStart in stride(from: 0, to: benchmarkRowCount, by: 2) {
            let leftIndex = pairStart
            let leftLabel = String(format: "%02d", leftIndex)
            let rightIndex = pairStart + 1

            let leftCell = """
                                    <HStack spacing="16" style="padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 18, style: .continuous)).focusable(true)">
                                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary).frame(width: 56, alignment: .leading)">#\(leftLabel)</Text>
                                        <Text id="bench-cell-\(leftIndex)" style="font(.callout).monospaced().lineLimit(1).minimumScaleFactor(0.8)">idle</Text>
                                        <Spacer />
                                    </HStack>
            """

            let rightCell: String
            if rightIndex < benchmarkRowCount {
                let rightLabel = String(format: "%02d", rightIndex)
                rightCell = """
                                    <HStack spacing="16" style="padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 18, style: .continuous)).focusable(true)">
                                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary).frame(width: 56, alignment: .leading)">#\(rightLabel)</Text>
                                        <Text id="bench-cell-\(rightIndex)" style="font(.callout).monospaced().lineLimit(1).minimumScaleFactor(0.8)">idle</Text>
                                        <Spacer />
                                    </HStack>
                """
            } else {
                rightCell = """
                                    <Spacer />
                """
            }

            rows += """
                            <HStack spacing="24" style="frame(maxWidth: .infinity)">
            \(leftCell)
            \(rightCell)
                            </HStack>
            """
            rows += "\n"
        }

        return """
        <ScrollView>
            <VStack alignment="leading" spacing="36" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.title2).bold()">Live Burst Benchmark</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">200 atomic RenderOps per burst (100 text + 100 attribute diffs) timed with OSSignposter.</Text>
                </VStack>

                <HStack spacing="24" style="frame(maxWidth: .infinity)">
                    <VStack alignment="leading" spacing="8" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous))">
                        <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">Last Burst</Text>
                        <Text id="bench-hud-last" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="8" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous))">
                        <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">p50 (&lt; 4 ms)</Text>
                        <Text id="bench-hud-p50" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="8" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous))">
                        <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">p95 (&lt; 8 ms)</Text>
                        <Text id="bench-hud-p95" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">-- ms</Text>
                    </VStack>
                    <VStack alignment="leading" spacing="8" style="padding(28).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 24, style: .continuous))">
                        <Text style="font(.caption).foregroundStyle(.secondary).lineLimit(1)">Bursts Run</Text>
                        <Text id="bench-hud-runs" style="font(.title3).bold().monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)">0</Text>
                    </VStack>
                </HStack>

                <HStack spacing="28" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Button id="btn-benchmark-burst" style="buttonStyle(.borderedProminent)">
                        <Label systemImage="bolt.fill">
                            <Text style="lineLimit(1)">Run Burst</Text>
                        </Label>
                    </Button>
                    <Button id="btn-benchmark-series" style="buttonStyle(.bordered)">
                        <Text style="lineLimit(1)">Run 10x</Text>
                    </Button>
                    <Spacer />
                    <Button id="btn-benchmark-reset" role="destructive" style="buttonStyle(.bordered)">
                        <Text style="lineLimit(1)">Reset</Text>
                    </Button>
                </HStack>

                <LazyVStack alignment="leading" spacing="16" style="frame(maxWidth: .infinity, alignment: .leading)">
        \(rows)            </LazyVStack>
            </VStack>
        </ScrollView>
        """
    }()

    // MARK: - Private Helpers

    private static func tvXMLEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

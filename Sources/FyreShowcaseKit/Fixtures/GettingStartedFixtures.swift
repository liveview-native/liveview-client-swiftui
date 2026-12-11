import Foundation

extension ShowcaseFixtures {
    // MARK: - Screen 1: Counter & Live Diffs (/counter)

    public static let counterVML: String = """
    <ScrollView>
        <VStack spacing="20" style="padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title).bold()">Counter &amp; Live Diffs</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Each tap sends a trusted activate event to LocalVMLMockHost and applies atomic RenderOp.setText diffs without re-parsing the view tree.</Text>
            </VStack>

            <VStack spacing="22" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <VStack spacing="6">
                    <Text id="counter-value" style="font(Font.system(size: 64, weight: .semibold, design: .rounded)).monospacedDigit()">0</Text>
                    <Text id="counter-status" style="font(.callout).foregroundStyle(.secondary)">Ready - 0 interactions</Text>
                </VStack>

                <HStack spacing="12">
                    <Button id="btn-counter-decrement" style="buttonStyle(.bordered).controlSize(.large).buttonBorderShape(.capsule)">
                        <Label systemImage="minus">
                            <Text>-1</Text>
                        </Label>
                    </Button>
                    <Button id="btn-counter-increment" style="buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)">
                        <Label systemImage="plus">
                            <Text>+1</Text>
                        </Label>
                    </Button>
                </HStack>

                <Divider />

                <HStack spacing="10">
                    <Button id="btn-counter-sub-ten" style="buttonStyle(.bordered)">
                        <Label systemImage="backward.fill">
                            <Text>-10</Text>
                        </Label>
                    </Button>
                    <Button id="btn-counter-add-ten" style="buttonStyle(.bordered)">
                        <Label systemImage="forward.fill">
                            <Text>+10</Text>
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

            <VStack alignment="leading" spacing="10" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <HStack spacing="8">
                    <Image systemName="waveform.path.ecg" style="foregroundStyle(.blue)" />
                    <Text style="font(.headline)">Recent Atomic Diffs</Text>
                </HStack>
                <Text id="counter-history" style="font(.caption).monospaced().foregroundStyle(.secondary).lineSpacing(4).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">No diffs applied yet - tap any button above.</Text>
            </VStack>

            <HStack spacing="12" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                <Image systemName="bolt.horizontal.circle.fill" style="font(.title3).foregroundStyle(.blue)" />
                <VStack alignment="leading" spacing="2">
                    <Text style="font(.subheadline).bold()">Single-node diffing</Text>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Only the changed text nodes update per tap; the surrounding SwiftUI view hierarchy stays untouched.</Text>
                </VStack>
            </HStack>
        </VStack>
    </ScrollView>
    """

    // MARK: - Screen 2: Typography & Text (/typography)

    public static let typographyVML: String = """
    <ScrollView>
        <VStack spacing="20" style="padding(20).frame(maxWidth: 640).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                <Text style="font(.title).bold()">Typography &amp; Text</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Remote @font-face web fonts, Dynamic Type scale, weights, designs, inline composed Text spans, Markdown rendering, formatters, live dates, and text layout modifiers.</Text>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <HStack>
                    <Label systemImage="arrow.down.circle.fill" style="font(.headline).foregroundStyle(.indigo)">
                        <Text>Remote Web Fonts (@font-face)</Text>
                    </Label>
                    <Spacer />
                    <Text id="font-remote-badge" style="font(.caption2).monospaced().bold().foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 4).background(.quinary, in: .capsule)">fallback</Text>
                </HStack>

                <Text style="font(.caption).foregroundStyle(.secondary)">Fetches raw SFNT (.ttf/.otf/.ttc) bytes via FyreFontResourceFetcher, persists them in Library/Caches, registers with CoreText, maps CSS family + weight/italic aliases, and swaps live with zero manual redraw.</Text>

                <VStack alignment="leading" spacing="8" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.indigo.opacity(0.08), in: .rect(cornerRadius: 12, style: .continuous))">
                    <Text id="font-editorial-sample" style="font(.custom(&quot;FyreEditorial&quot;, size: 26))">The quick brown fox jumps over the lazy dog.</Text>
                    <Text id="font-editorial-italic-sample" style="font(.custom(&quot;FyreEditorial&quot;, size: 17).italic()).foregroundStyle(.secondary)">Italic CSS alias resolved to its registered CoreText face.</Text>
                    <Text id="font-typewriter-sample" style="font(.custom(&quot;FyreTypewriter&quot;, size: 18)).foregroundStyle(.indigo)">let swap = FyreFontRegistry.loadFont(.swap)</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">
                        Inline spans swap too: <Text style="font(.custom(&quot;FyreEditorial&quot;, size: 18)).foregroundStyle(.primary)">FyreEditorial</Text> + <Text style="font(.custom(&quot;FyreTypewriter&quot;, size: 16)).foregroundStyle(.indigo)">FyreTypewriter</Text>.
                    </Text>
                </VStack>

                <HStack spacing="8">
                    <Button id="btn-font-load-editorial" style="buttonStyle(.borderedProminent).controlSize(.small)">
                        <Text>Fetch Editorial</Text>
                    </Button>
                    <Button id="btn-font-load-typewriter" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text>Fetch Typewriter</Text>
                    </Button>
                    <Spacer />
                    <Button id="btn-font-reset" style="buttonStyle(.bordered).controlSize(.small)">
                        <Text>Reset</Text>
                    </Button>
                </HStack>

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Live HTTPS Web Fonts (Google Fonts .ttf -> alias: FyreRemoteCustom)</Text>
                    <HStack spacing="8">
                        <Button id="btn-font-load-playfair" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text>Playfair</Text>
                        </Button>
                        <Button id="btn-font-load-jetbrains" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text>JetBrains Mono</Text>
                        </Button>
                        <Button id="btn-font-load-pacifico" style="buttonStyle(.bordered).controlSize(.small)">
                            <Text>Pacifico</Text>
                        </Button>
                    </HStack>
                    <HStack spacing="8">
                        <TextField id="font-custom-url" prompt="https://.../Font-Regular.ttf" value="" style="textFieldStyle(.roundedBorder)" />
                        <Button id="btn-font-load-url" style="buttonStyle(.borderedProminent).controlSize(.small)">
                            <Text>Fetch URL</Text>
                        </Button>
                    </HStack>
                    <Text id="font-custom-url-sample" style="font(.custom(&quot;FyreRemoteCustom&quot;, size: 22))">Custom remote font preview — 0123456789</Text>
                </VStack>

                <Text id="font-remote-status" style="font(.caption).monospaced().foregroundStyle(.secondary)">Ready — tap a preset or fetch any HTTPS .ttf/.otf URL to watch CoreText register &amp; swap live.</Text>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Dynamic Type Scale</Text>
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack>
                        <Text style="font(.largeTitle)">Large Title</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.largeTitle</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.title)">Title</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.title</Text>
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.title2)">Title 2</Text>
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
                        <Text style="font(.body)">Body</Text>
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
                        <Text style="font(.footnote)">Footnote</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.footnote</Text>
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
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Designs, Weights &amp; Decorations</Text>

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Font Designs</Text>
                    <HStack>
                        <Text style="font(.title3).fontDesign(.default)">Default Sans</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.default</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.title3).fontDesign(.rounded)">Rounded Design</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.rounded</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.title3).fontDesign(.serif)">Serif Design</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.serif</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.title3).fontDesign(.monospaced)">Monospaced</Text>
                        <Spacer />
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.monospaced</Text>
                    </HStack>
                </VStack>

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Font Weights</Text>
                    <LazyVGrid columns="flexible, flexible" alignment="leading" spacing="8">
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

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Text Decorations &amp; Tabular Figures</Text>
                    <Text style="font(.callout).bold()">Bold style via .bold()</Text>
                    <Text style="font(.callout).italic()">Italic style via .italic()</Text>
                    <Text style="font(.callout).underline()">Standard .underline() decoration</Text>
                    <Text style="font(.callout).underline(true, pattern: .dot, color: .blue)">Dotted blue underline accent</Text>
                    <Text style="font(.callout).strikethrough()">Standard .strikethrough() decoration</Text>
                    <Text style="font(.callout).strikethrough(true, color: .red)">Red strikethrough removal</Text>
                    <HStack>
                        <Text style="font(.caption).monospaced().foregroundStyle(.secondary)">.monospacedDigit()</Text>
                        <Spacer />
                        <Text style="font(.callout).monospacedDigit().bold()">01:23:45.678</Text>
                    </HStack>
                    <HStack>
                        <Text style="font(.caption).foregroundStyle(.secondary)">Aligned tabular row</Text>
                        <Spacer />
                        <Text style="font(.callout).monospacedDigit().bold()">98:76:54.321</Text>
                    </HStack>
                </VStack>
            </VStack>

            <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Inline Composition &amp; Markdown</Text>

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Nested Text &amp; Inline SF Symbols</Text>
                    <Text style="font(.body).lineSpacing(4)">
                        Build native interfaces with <Text style="bold().foregroundStyle(.blue)">Fyre</Text> <Text style="foregroundStyle(.orange)"><Image systemName="bolt.fill" /></Text> using <Text style="italic().foregroundStyle(.purple)">nested Text spans</Text>, <Text style="underline(true, color: .teal)">styled underlines</Text>, <Text style="strikethrough()">revisions</Text>, and <Text style="monospaced().foregroundStyle(.pink)">inline code</Text>.
                    </Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">
                        Direct inline <Image systemName="sparkles" /> SF Symbols align smoothly on the <Text style="bold().foregroundStyle(.primary)">text baseline</Text>.
                    </Text>
                </VStack>

                <Divider />

                <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.caption).foregroundStyle(.secondary)">Markdown Attribute</Text>
                    <Text markdown="Native **AttributedString** Markdown renders *italics*, **bold**, ~~strikethrough~~, `inline code`, and [SwiftUI Docs](https://developer.apple.com/xcode/swiftui/)." style="font(.body).lineSpacing(4)" />
                </VStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Formatters &amp; Live Dates</Text>
                <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Currency (USD)</Text>
                        <Spacer />
                        <Text format="currency" currencyCode="USD" value="1249.95" style="font(.callout).bold().monospacedDigit()" />
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Percent</Text>
                        <Spacer />
                        <Text format="percent" value="0.875" style="font(.callout).bold().monospacedDigit()" />
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Number</Text>
                        <Spacer />
                        <Text format="number" value="1234567.89" style="font(.callout).bold().monospacedDigit()" />
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Relative Date</Text>
                        <Spacer />
                        <Text date="2026-12-09T20:00:00Z" dateStyle="relative" style="font(.callout).monospacedDigit().foregroundStyle(.blue)" />
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Date Style</Text>
                        <Spacer />
                        <Text date="2026-12-09T20:00:00Z" dateStyle="date" style="font(.callout)" />
                    </HStack>
                    <Divider />
                    <HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Time Style</Text>
                        <Spacer />
                        <Text date="2026-12-09T20:00:00Z" dateStyle="time" style="font(.callout).monospacedDigit()" />
                    </HStack>
                </VStack>
            </VStack>

            <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                <Text style="font(.headline)">Spacing &amp; Alignment</Text>
                <Text style="font(.subheadline).bold().tracking(2).foregroundStyle(.purple)">TRACKING(2) LETTER SPACING</Text>
                <Divider />
                <Text style="font(.body).foregroundStyle(.secondary).lineSpacing(6).multilineTextAlignment(.center).frame(maxWidth: .infinity)">Multi-line copy using lineSpacing(6) and multilineTextAlignment(.center) stays balanced and readable across iPhone, iPad, and macOS layouts.</Text>
            </VStack>
        </VStack>
    </ScrollView>
    """
}

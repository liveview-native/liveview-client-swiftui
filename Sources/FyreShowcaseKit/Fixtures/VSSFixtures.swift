import Foundation

extension ShowcaseFixtures {
    // MARK: - VSS 1.0 Core Stylesheets (/styles/tokens.vss & /styles/showcase.vss)

    public static let vssTokensStylesheetPath = "/styles/tokens.vss"
    public static let vssShowcaseStylesheetPath = "/styles/showcase.vss"

    /// Framework-agnostic design token & `@font-face` stylesheet (`Content-Type: text/vss`).
    ///
    /// Imported into `layer(tokens)` by `/styles/showcase.vss` and adapted per color scheme
    /// and Apple device target via CSS Media Queries Level 4/5.
    public static let vssTokensStylesheet: String = """
    @font-face {
        font-family: "VSSEditorial";
        src: url("https://fonts.fyre.local/editorial.ttf") format("truetype");
        font-weight: 400;
        font-style: normal;
        font-display: swap;
    }

    @layer tokens {
        :root {
            --brand-primary: #4f46e5;
            --brand-accent: #6366f1;
            --surface-card: .background;
            --surface-subtle: .quinary;
            --text-muted: .secondary;
            --card-pad: 16;
            --card-radius: 16;
            --heading-size: 22;
        }

        @media (prefers-color-scheme: dark) {
            :root {
                --brand-primary: #818cf8;
                --brand-accent: #a5b4fc;
                --surface-card: .regularMaterial;
                --surface-subtle: .quaternary;
            }
        }

        @media (target: watchos) {
            :root {
                --card-pad: 10;
                --card-radius: 14;
                --heading-size: 17;
                --surface-card: .quaternary.opacity(0.65);
            }
        }

        @media (target: tvos) {
            :root {
                --card-pad: 32;
                --card-radius: 28;
                --heading-size: 34;
                --surface-card: .ultraThinMaterial;
                --surface-subtle: .regularMaterial;
            }
        }
    }
    """

    /// SwiftUI-dialect VSS 1.0 Core stylesheet (`Content-Type: text/swiftui+vss`) exercising
    /// `@import`, `@layer`, CSS Nesting (`&`), `var()`, `attr()`, `@supports (glassEffect())`,
    /// `reset;`, and §11 cross-rule Text+View modifier merging.
    public static let vssShowcaseStylesheet: String = """
    @import url("/styles/tokens.vss") layer(tokens);
    @layer tokens, base, components, utilities;

    @layer base {
        .vss-card {
            padding(var(--card-pad));
            frame(maxWidth: .infinity, alignment: .leading);
            background(var(--surface-card), in: .rect(cornerRadius: var(--card-radius), style: .continuous));
            shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4);
        }

        .vss-pill {
            font(.caption2);
            bold();
            foregroundStyle(var(--brand-primary));
            padding(.horizontal, 10);
            padding(.vertical, 4);
            background(var(--brand-primary).opacity(0.14), in: .capsule);
        }

        Text.vss-heading {
            font(.custom("VSSEditorial", size: var(--heading-size)));
            foregroundStyle(var(--brand-primary));
        }

        Text.vss-caption {
            font(.caption);
            foregroundStyle(var(--text-muted));
        }

        Button.vss-btn {
            buttonStyle(.bordered);
            tint(var(--brand-primary));
        }

        Button.vss-btn-prominent {
            buttonStyle(.borderedProminent);
            tint(var(--brand-primary));
        }
    }

    @layer components {
        .vss-card {
            &[data-pad] {
                reset;
                padding(attr(data-pad type(<number>), 14));
                frame(maxWidth: .infinity, alignment: .leading);
                background(var(--surface-card), in: .rect(cornerRadius: attr(data-radius type(<number>), 14), style: .continuous));
                shadow(color: var(--brand-primary).opacity(0.16), radius: 14, x: 0, y: 4);
            }

            &.compact {
                --card-pad: 8;
                --card-radius: 10;
                reset;
                padding(var(--card-pad));
                frame(maxWidth: .infinity, alignment: .leading);
                background(var(--surface-card), in: .rect(cornerRadius: var(--card-radius), style: .continuous));
                shadow(color: var(--brand-primary).opacity(0.12), radius: 8, x: 0, y: 2);
            }

            &.highlighted {
                overlay(var(--brand-primary).opacity(0.10), in: .rect(cornerRadius: var(--card-radius), style: .continuous));
                shadow(color: var(--brand-primary).opacity(0.32), radius: 18, x: 0, y: 6);
            }

            &.ocean {
                --brand-primary: #0ea5e9;
                --brand-accent: #38bdf8;
            }

            &.emerald {
                --brand-primary: #10b981;
                --brand-accent: #34d399;
            }

            &.amber {
                --brand-primary: #f59e0b;
                --brand-accent: #fbbf24;
            }

            & .vss-subpanel {
                padding(12);
                frame(maxWidth: .infinity, alignment: .leading);
                background(var(--surface-subtle), in: .rect(cornerRadius: 12, style: .continuous));
            }
        }

        .vss-padded {
            padding(10);
            frame(maxWidth: .infinity, alignment: .leading);
            background(var(--brand-primary).opacity(0.10), in: .rect(cornerRadius: 10, style: .continuous));
        }

        .vss-emph {
            bold();
            italic();
            foregroundStyle(var(--brand-primary));
        }

        @supports (glassEffect()) {
            .vss-glass-bar {
                padding(var(--card-pad));
                frame(maxWidth: .infinity, alignment: .leading);
                glassEffect(.regular, in: .rect(cornerRadius: var(--card-radius), style: .continuous));
            }
        }

        @supports not (glassEffect()) {
            .vss-glass-bar {
                padding(var(--card-pad));
                frame(maxWidth: .infinity, alignment: .leading);
                background(.regularMaterial, in: .rect(cornerRadius: var(--card-radius), style: .continuous));
            }
        }
    }

    @layer utilities {
        .vss-unstyled {
            reset;
            padding(10);
        }
    }
    """

    // MARK: - iOS / iPadOS / macOS / visionOS (/vss)

    public static let vssStylesheetsVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <link rel="stylesheet" type="text/swiftui+vss" href="/styles/showcase.vss" />
            <style type="text/swiftui+vss">
                .vss-inline-badge {
                    font(.caption2);
                    bold();
                    padding(.horizontal, 10);
                    padding(.vertical, 4);
                    background(var(--brand-primary), in: .capsule);
                    foregroundStyle(.white);
                }
            </style>
        </head>
        <body>
            <ScrollView>
                <VStack alignment="leading" spacing="20" style="padding(20).frame(maxWidth: 680).frame(maxWidth: .infinity)">
                    <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <HStack spacing="10">
                            <Image systemName="paintbrush.pointed.fill" style="font(.title2).foregroundStyle(.indigo)" />
                            <Text style="font(.title).bold()">View Style Sheets (VSS)</Text>
                            <Spacer />
                            <Text class="vss-pill">VSS 1.0 Core</Text>
                        </HStack>
                        <Text class="vss-caption">External /styles/showcase.vss + @import /styles/tokens.vss + inline &lt;style&gt; compiled by LocalVSSEngine with incremental interned commits.</Text>
                    </VStack>

                    <VStack id="vss-live-card" class="vss-card" data-pad="16" data-radius="16" alignment="leading" spacing="14">
                        <HStack spacing="10">
                            <Text id="vss-live-heading" class="vss-heading">Editorial Card Surface</Text>
                            <Spacer />
                            <Text id="vss-inline-badge" class="vss-inline-badge">Inline &lt;style&gt;</Text>
                        </HStack>

                        <Text id="vss-merged-demo" class="vss-padded vss-emph">§11 Cross-rule merge: .vss-padded padding(10) + .vss-emph bold() &amp; italic()</Text>

                        <Divider />

                        <VStack alignment="leading" spacing="8" class="vss-subpanel">
                            <Text id="vss-live-status" class="vss-caption">classes: vss-card · theme: default (#4f46e5) · data-pad: 16 · compact: off · highlight: off · reset: off</Text>
                            <HStack spacing="8">
                                <Text class="vss-pill">@layer</Text>
                                <Text class="vss-pill">@font-face</Text>
                                <Text class="vss-pill">var()</Text>
                                <Text class="vss-pill">attr()</Text>
                                <Text class="vss-pill">&amp; nesting</Text>
                            </HStack>
                        </VStack>
                    </VStack>

                    <VStack alignment="leading" spacing="14" class="vss-card">
                        <HStack spacing="8">
                            <Image systemName="slider.horizontal.3" style="font(.headline).foregroundStyle(.indigo)" />
                            <Text style="font(.headline)">Live Cascade &amp; Token Controls</Text>
                            <Spacer />
                            <Text class="vss-pill">Zero Reload</Text>
                        </HStack>
                        <Text class="vss-caption">Mutate classes, inherited --brand-primary tokens, and data-pad attributes via atomic emitOps diffs.</Text>

                        <HStack spacing="10">
                            <Button id="vss-toggle-compact" class="vss-btn">
                                <Label systemImage="arrow.down.right.and.arrow.up.left">
                                    <Text id="vss-toggle-compact-label">Compact: Off</Text>
                                </Label>
                            </Button>
                            <Button id="vss-toggle-highlight" class="vss-btn">
                                <Label systemImage="sparkles">
                                    <Text id="vss-toggle-highlight-label">Highlight: Off</Text>
                                </Label>
                            </Button>
                            <Button id="vss-toggle-reset" class="vss-btn">
                                <Label systemImage="eraser.line.dashed">
                                    <Text id="vss-toggle-reset-label">Reset: Off</Text>
                                </Label>
                            </Button>
                        </HStack>

                        <HStack spacing="10">
                            <Button id="vss-cycle-theme" class="vss-btn-prominent">
                                <Label systemImage="paintpalette.fill">
                                    <Text id="vss-cycle-theme-label">Theme: Default</Text>
                                </Label>
                            </Button>
                            <Button id="vss-cycle-pad" class="vss-btn">
                                <Label systemImage="arrow.up.left.and.arrow.down.right">
                                    <Text id="vss-cycle-pad-label">data-pad: 16</Text>
                                </Label>
                            </Button>
                        </HStack>
                    </VStack>

                    <VStack id="vss-glass-card" alignment="leading" spacing="10" class="vss-glass-bar">
                        <HStack spacing="8">
                            <Image systemName="sparkles.rectangle.stack" style="font(.headline).foregroundStyle(.indigo)" />
                            <Text style="font(.headline)">@supports (glassEffect()) &amp; @media</Text>
                            <Spacer />
                            <Text class="vss-pill">Progressive</Text>
                        </HStack>
                        <Text class="vss-caption">Applies Liquid Glass via @supports (glassEffect()) on OS 26+ and falls back to .regularMaterial on earlier OS releases via @supports not (glassEffect()), while /styles/tokens.vss adapts tokens for dark mode, watchOS, and tvOS.</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="10" class="vss-card">
                        <Text style="font(.caption).bold().foregroundStyle(.secondary)">ACTIVE CASCADE LAYERS</Text>
                        <HStack spacing="10">
                            <Text class="vss-pill">1. tokens</Text>
                            <Text style="font(.caption).bold()">/styles/tokens.vss (text/vss)</Text>
                            <Spacer />
                            <Text class="vss-caption">@font-face + @media</Text>
                        </HStack>
                        <HStack spacing="10">
                            <Text class="vss-pill">2. base</Text>
                            <Text style="font(.caption).bold()">.vss-card, .vss-pill, Text.vss-heading</Text>
                            <Spacer />
                            <Text class="vss-caption">Shared primitives</Text>
                        </HStack>
                        <HStack spacing="10">
                            <Text class="vss-pill">3. components</Text>
                            <Text style="font(.caption).bold()">&amp; nesting, attr(), @supports</Text>
                            <Spacer />
                            <Text class="vss-caption">State &amp; theme variants</Text>
                        </HStack>
                        <HStack spacing="10">
                            <Text class="vss-pill">4. utilities</Text>
                            <Text style="font(.caption).bold()">.vss-unstyled { reset; padding(10); }</Text>
                            <Spacer />
                            <Text class="vss-caption">Layer override</Text>
                        </HStack>
                    </VStack>
                </VStack>
            </ScrollView>
        </body>
    </vml>
    """

    // MARK: - Apple TV (tvOS) 10-Foot Widescreen Fixture (/vss)

    public static let tvVSSStylesheetsVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <link rel="stylesheet" type="text/swiftui+vss" href="/styles/showcase.vss" />
            <style type="text/swiftui+vss">
                .vss-inline-badge {
                    font(.caption);
                    bold();
                    padding(.horizontal, 16);
                    padding(.vertical, 6);
                    background(var(--brand-primary), in: .capsule);
                    foregroundStyle(.white);
                }
            </style>
        </head>
        <body>
            <ScrollView>
                <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                    <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                        <HStack spacing="16">
                            <Image systemName="paintbrush.pointed.fill" style="font(.title2).foregroundStyle(.indigo)" />
                            <Text style="font(.title2).bold()">View Style Sheets (VSS)</Text>
                            <Spacer />
                            <Text class="vss-pill">VSS 1.0 Core · @media (target: tvos)</Text>
                        </HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Shared /styles/showcase.vss &amp; /styles/tokens.vss adapted for 10-foot Apple TV canvases with live incremental interned style commits.</Text>
                    </VStack>

                    <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                        <VStack id="vss-live-card" class="vss-card" data-pad="16" data-radius="16" alignment="leading" spacing="22">
                            <HStack spacing="14">
                                <Text id="vss-live-heading" class="vss-heading">Editorial Card Surface</Text>
                                <Spacer />
                                <Text id="vss-inline-badge" class="vss-inline-badge">Inline &lt;style&gt;</Text>
                            </HStack>

                            <Text id="vss-merged-demo" class="vss-padded vss-emph">§11 Cross-rule merge: .vss-padded padding(10) + .vss-emph bold() &amp; italic()</Text>

                            <Divider />

                            <VStack alignment="leading" spacing="12" class="vss-subpanel">
                                <Text id="vss-live-status" class="vss-caption">classes: vss-card · theme: default (#4f46e5) · data-pad: 16 · compact: off · highlight: off · reset: off</Text>
                                <HStack spacing="12">
                                    <Text class="vss-pill">@layer</Text>
                                    <Text class="vss-pill">var()</Text>
                                    <Text class="vss-pill">attr()</Text>
                                    <Text class="vss-pill">&amp; nesting</Text>
                                </HStack>
                            </VStack>
                        </VStack>

                        <VStack alignment="leading" spacing="28" class="vss-card">
                            <Text style="font(.headline)">Remote Cascade Controls</Text>

                            <HStack spacing="24">
                                <Button id="vss-toggle-compact" class="vss-btn">
                                    <Label systemImage="arrow.down.right.and.arrow.up.left">
                                        <Text id="vss-toggle-compact-label">Compact: Off</Text>
                                    </Label>
                                </Button>
                                <Button id="vss-toggle-highlight" class="vss-btn">
                                    <Label systemImage="sparkles">
                                        <Text id="vss-toggle-highlight-label">Highlight: Off</Text>
                                    </Label>
                                </Button>
                            </HStack>

                            <HStack spacing="24">
                                <Button id="vss-toggle-reset" class="vss-btn">
                                    <Label systemImage="eraser.line.dashed">
                                        <Text id="vss-toggle-reset-label">Reset: Off</Text>
                                    </Label>
                                </Button>
                                <Button id="vss-cycle-pad" class="vss-btn">
                                    <Label systemImage="arrow.up.left.and.arrow.down.right">
                                        <Text id="vss-cycle-pad-label">data-pad: 16</Text>
                                    </Label>
                                </Button>
                            </HStack>

                            <Button id="vss-cycle-theme" class="vss-btn-prominent">
                                <Label systemImage="paintpalette.fill">
                                    <Text id="vss-cycle-theme-label">Theme: Default</Text>
                                </Label>
                            </Button>
                        </VStack>
                    </HStack>

                    <VStack id="vss-glass-card" alignment="leading" spacing="14" class="vss-glass-bar" style="focusable(true)">
                        <HStack spacing="14">
                            <Image systemName="sparkles.rectangle.stack" style="font(.headline).foregroundStyle(.indigo)" />
                            <Text style="font(.headline)">@supports (glassEffect()) &amp; @media (target: tvos)</Text>
                            <Spacer />
                            <Text class="vss-pill">Progressive</Text>
                        </HStack>
                        <Text style="font(.callout).foregroundStyle(.secondary)">Automatically enables Liquid Glass on tvOS 26+ via @supports (glassEffect()) with a .regularMaterial fallback, while tokens.vss elevates --card-pad (32) and --card-radius (28) for living-room viewing.</Text>
                    </VStack>
                </VStack>
            </ScrollView>
        </body>
    </vml>
    """

    // MARK: - Apple Watch (watchOS) Compact OLED Fixture (/vss)

    public static let watchVSSStylesheetsVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <link rel="stylesheet" type="text/swiftui+vss" href="/styles/showcase.vss" />
            <style type="text/swiftui+vss">
                .vss-inline-badge {
                    font(.caption2);
                    bold();
                    padding(.horizontal, 8);
                    padding(.vertical, 3);
                    background(var(--brand-primary), in: .capsule);
                    foregroundStyle(.white);
                }
            </style>
        </head>
        <body>
            <ScrollView>
                <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                    <HStack spacing="6">
                        <Image systemName="paintbrush.pointed.fill" style="font(.caption).foregroundStyle(.indigo)" />
                        <Text style="font(.title3).bold().lineLimit(1).minimumScaleFactor(0.8)">VSS Styles</Text>
                    </HStack>

                    <VStack id="vss-live-card" class="vss-card" data-pad="16" data-radius="16" alignment="leading" spacing="8">
                        <Text id="vss-live-heading" class="vss-heading">Editorial Card</Text>
                        <Text id="vss-inline-badge" class="vss-inline-badge">Inline &lt;style&gt;</Text>
                        <Text id="vss-merged-demo" class="vss-padded vss-emph">§11 Merge: pad + bold + italic</Text>
                        <Text id="vss-live-status" class="vss-caption">classes: vss-card · theme: default (#4f46e5) · data-pad: 16 · compact: off · highlight: off · reset: off</Text>
                    </VStack>

                    <VStack alignment="leading" spacing="6" class="vss-card">
                        <Text style="font(.caption2).bold().foregroundStyle(.secondary)">CONTROLS</Text>
                        <HStack spacing="6">
                            <Button id="vss-toggle-compact" class="vss-btn" style="controlSize(.small)">
                                <Text id="vss-toggle-compact-label" style="font(.caption2).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)">Compact: Off</Text>
                            </Button>
                            <Button id="vss-toggle-highlight" class="vss-btn" style="controlSize(.small)">
                                <Text id="vss-toggle-highlight-label" style="font(.caption2).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)">Highlight: Off</Text>
                            </Button>
                        </HStack>
                        <HStack spacing="6">
                            <Button id="vss-toggle-reset" class="vss-btn" style="controlSize(.small)">
                                <Text id="vss-toggle-reset-label" style="font(.caption2).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)">Reset: Off</Text>
                            </Button>
                            <Button id="vss-cycle-pad" class="vss-btn" style="controlSize(.small)">
                                <Text id="vss-cycle-pad-label" style="font(.caption2).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)">data-pad: 16</Text>
                            </Button>
                        </HStack>
                        <Button id="vss-cycle-theme" class="vss-btn-prominent" style="controlSize(.small)">
                            <Text id="vss-cycle-theme-label" style="font(.caption2).bold().lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)">Theme: Default</Text>
                        </Button>
                    </VStack>

                    <VStack id="vss-glass-card" alignment="leading" spacing="6" class="vss-glass-bar">
                        <Text class="vss-pill">@supports &amp; @media</Text>
                        <Text class="vss-caption">Liquid Glass on watchOS 26+ with .regularMaterial fallback and watchOS token scale.</Text>
                    </VStack>
                </VStack>
            </ScrollView>
        </body>
    </vml>
    """
}

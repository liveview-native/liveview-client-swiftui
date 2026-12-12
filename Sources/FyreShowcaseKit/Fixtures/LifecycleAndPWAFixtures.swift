import Foundation

extension ShowcaseFixtures {
    // MARK: - App-Bundled Tier 3 Lifecycle Fallback (All 5 Apple Platforms)

    /// App-bundled VML §3.3 `<head>` lifecycle templates used as the Tier 3 fallback
    /// across iOS 18+, macOS 15+, tvOS 18+, watchOS 11+, and visionOS 2+.
    ///
    /// Uses exclusively modifiers available on all five Apple platforms so bundled
    /// lifecycle rendering and automated fixture validation remain clean everywhere.
    public static let bundledLifecycleVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" presentation="replace" spacing="12" style="padding(20).frame(maxWidth: 420)">
                <Text style="font(.caption2).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.16), in: .capsule)">App-Bundled Fallback (Tier 3)</Text>
                <Image systemName="flame.fill" style="font(.title2).foregroundStyle(.orange)" />
                <Text style="font(.headline).bold().multilineTextAlignment(.center)">Starting Fyre Showcase</Text>
                <ProgressView />
                <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Loading initial route using app-bundled launch template.</Text>
            </VStack>

            <VStack template="connecting" spacing="10" style="padding(16).frame(maxWidth: 400).background(.orange.opacity(0.10), in: .rect(cornerRadius: 16, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.16), in: .capsule)">App-Bundled Fallback (Tier 3)</Text>
                <HStack spacing="8">
                    <ProgressView />
                    <Text style="font(.subheadline).bold()">Connecting...</Text>
                </HStack>
                <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Waiting for the live document response.</Text>
            </VStack>

            <VStack template="disconnected" spacing="12" style="padding(18).frame(maxWidth: 420).background(.orange.opacity(0.10), in: .rect(cornerRadius: 16, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.16), in: .capsule)">App-Bundled Fallback (Tier 3)</Text>
                <Image systemName="wifi.slash" style="font(.title2).foregroundStyle(.orange)" />
                <Text style="font(.headline).bold().multilineTextAlignment(.center)">Offline — Connection Lost</Text>
                <Text context="errorMessage" style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">You are currently offline. Check your connection and try again.</Text>
                <Button action="retry" style="buttonStyle(.borderedProminent)">Try Again</Button>
            </VStack>

            <VStack template="error" spacing="12" style="padding(20).frame(maxWidth: 420)">
                <Text style="font(.caption2).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.16), in: .capsule)">App-Bundled Fallback (Tier 3)</Text>
                <Image systemName="exclamationmark.triangle.fill" style="font(.title2).foregroundStyle(.orange)" />
                <Text style="font(.headline).bold().multilineTextAlignment(.center)">Unable to Load Route</Text>
                <Text context="errorMessage" style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">An unexpected error prevented this route from loading.</Text>
                <HStack spacing="10">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Go Back</Button>
                </HStack>
            </VStack>
        </head>
    </vml>
    """

    // MARK: - iOS / iPadOS / macOS / visionOS (/lifecycle, /lifecycle/cached, /lifecycle/uncached)

    public static let lifecycleAndPWAVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" presentation="replace" spacing="14" style="padding(28).frame(maxWidth: 480)">
                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 12).padding(.vertical, 5).background(.purple.opacity(0.16), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Image systemName="antenna.radiowaves.left.and.right" style="font(Font.system(size: 40)).foregroundStyle(.purple)" />
                <Text style="font(.title2).bold().multilineTextAlignment(.center)">Fyre Lifecycle &amp; PWA</Text>
                <ProgressView />
                <Text style="font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)">Branded server launch template rendered via presentation=&quot;replace&quot; before the first body commit arrives.</Text>
            </VStack>

            <HStack template="connecting" presentation="overlay" spacing="10" style="padding(.horizontal, 16).padding(.vertical, 10).background(.regularMaterial, in: .capsule).shadow(color: Color(white: 0, opacity: 0.14), radius: 12, x: 0, y: 4)">
                <ProgressView />
                <VStack alignment="leading" spacing="2">
                    <Text style="font(.caption2).bold().foregroundStyle(.purple)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                    <Text style="font(.caption).foregroundStyle(.secondary)">Reconnecting live route...</Text>
                </VStack>
            </HStack>

            <VStack template="disconnected" presentation="overlay" spacing="12" style="padding(18).frame(maxWidth: 520).background(.regularMaterial, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.16), radius: 16, x: 0, y: 6)">
                <HStack spacing="8">
                    <Image systemName="wifi.slash" style="font(.headline).foregroundStyle(.purple)" />
                    <Text style="font(.headline).bold()">Offline Overlay</Text>
                    <Spacer />
                    <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 4).background(.purple.opacity(0.16), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                </HStack>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)">This route is not in the offline cache. Your live screen state remains intact underneath.</Text>
                <HStack spacing="10" style="frame(maxWidth: .infinity, alignment: .trailing)">
                    <Button action="back" style="buttonStyle(.bordered)">Dismiss</Button>
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                </HStack>
            </VStack>

            <VStack template="error" presentation="replace" spacing="14" style="padding(28).frame(maxWidth: 500)">
                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 12).padding(.vertical, 5).background(.purple.opacity(0.16), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Image systemName="exclamationmark.octagon.fill" style="font(Font.system(size: 42)).foregroundStyle(.red)" />
                <HStack spacing="6" style="padding(.horizontal, 12).padding(.vertical, 4).background(.red.opacity(0.14), in: .capsule)">
                    <Text style="font(.caption).bold().foregroundStyle(.red)">HTTP</Text>
                    <Text context="statusCode" style="font(.caption).bold().monospacedDigit().foregroundStyle(.red)">503</Text>
                </HStack>
                <Text style="font(.title2).bold().multilineTextAlignment(.center)">Server Error Takeover</Text>
                <Text context="errorMessage" style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Upstream server failed while loading this route. Live state underneath is preserved when you return.</Text>
                <HStack spacing="12" style="padding(.top, 4)">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Back to App</Button>
                </HStack>
            </VStack>
        </head>
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Lifecycle &amp; PWA">
                <ScrollView style='navigationTitle("Lifecycle &amp; PWA")'>
                    <VStack alignment="leading" spacing="20" style="padding(20).frame(maxWidth: 680).frame(maxWidth: .infinity)">
                        <VStack alignment="leading" spacing="12" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                            <HStack spacing="10">
                                <Image systemName="antenna.radiowaves.left.and.right" style="font(.title2).foregroundStyle(.purple)" />
                                <Text style="font(.title2).bold()">Lifecycle &amp; PWA</Text>
                                <Spacer />
                                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 4).background(.purple.opacity(0.14), in: .capsule)">VML §3.3</Text>
                            </HStack>
                            <Text style="font(.subheadline).foregroundStyle(.secondary)">This document ships live &lt;head&gt; lifecycle templates that override the orange app-bundled fallback, persist per-origin to disk, and cooperate with PWA offline route caching.</Text>
                            <Divider />
                            <VStack alignment="leading" spacing="8" style="frame(maxWidth: .infinity, alignment: .leading)">
                                <Text style="font(.caption).bold().foregroundStyle(.secondary)">4-TIER TEMPLATE CASCADE</Text>
                                <HStack spacing="10">
                                    <Text style="font(.caption2).bold().monospaced().foregroundStyle(.purple).padding(.horizontal, 8).padding(.vertical, 3).background(.purple.opacity(0.14), in: .capsule)">Tier 1</Text>
                                    <Text style="font(.caption).bold()">Live &lt;head&gt;</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Active server overrides</Text>
                                </HStack>
                                <HStack spacing="10">
                                    <Text style="font(.caption2).bold().monospaced().foregroundStyle(.indigo).padding(.horizontal, 8).padding(.vertical, 3).background(.indigo.opacity(0.14), in: .capsule)">Tier 2</Text>
                                    <Text style="font(.caption).bold()">Disk Cache</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Persisted per-origin across relaunches</Text>
                                </HStack>
                                <HStack spacing="10">
                                    <Text style="font(.caption2).bold().monospaced().foregroundStyle(.orange).padding(.horizontal, 8).padding(.vertical, 3).background(.orange.opacity(0.16), in: .capsule)">Tier 3</Text>
                                    <Text style="font(.caption).bold()">App-Bundled</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Orange bundled VML fallback</Text>
                                </HStack>
                                <HStack spacing="10">
                                    <Text style="font(.caption2).bold().monospaced().foregroundStyle(.secondary).padding(.horizontal, 8).padding(.vertical, 3).background(.quinary, in: .capsule)">Tier 4</Text>
                                    <Text style="font(.caption).bold()">Built-in</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Minimal SwiftUI safety net</Text>
                                </HStack>
                            </VStack>
                        </VStack>

                        <VStack alignment="leading" spacing="14" style="padding(20).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                            <HStack spacing="8">
                                <Image systemName="memorychip.fill" style="font(.headline).foregroundStyle(.blue)" />
                                <Text style="font(.headline)">Live Screen State Preservation</Text>
                                <Spacer />
                                <Text style="font(.caption2).bold().foregroundStyle(.blue).padding(.horizontal, 8).padding(.vertical, 3).background(.blue.opacity(0.14), in: .capsule)">FyreNodeStore</Text>
                            </HStack>
                            <Text style="font(.caption).foregroundStyle(.secondary)">Increment this counter before triggering an offline overlay or HTTP 503 replace takeover to verify the live DOM tree stays intact underneath.</Text>
                            <HStack spacing="16" style="padding(14).frame(maxWidth: .infinity).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                                <VStack alignment="leading" spacing="2">
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Live Counter</Text>
                                    <Text id="lifecycle-counter-value" style="font(Font.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()">0</Text>
                                </VStack>
                                <Spacer />
                                <Button id="btn-lifecycle-increment" style="buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)">
                                    <Label systemImage="plus">
                                        <Text>Increment</Text>
                                    </Label>
                                </Button>
                            </HStack>
                        </VStack>

                        <VStack alignment="leading" spacing="12" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.headline)">Route &amp; Recovery Tests</Text>

                            <NavigationLink id="nav-lifecycle-cached" destination="/lifecycle/cached" style="buttonStyle(.plain)">
                                <HStack spacing="12" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4).contentShape(.rect)">
                                    <Image systemName="checkmark.icloud.fill" style="font(.title2).foregroundStyle(.green)" />
                                    <VStack alignment="leading" spacing="4">
                                        <Text style="font(.subheadline).bold().foregroundStyle(.primary)">PWA Offline-Cached Route — Works Offline</Text>
                                        <Text style="font(.caption).foregroundStyle(.secondary)">Navigates to /lifecycle/cached. Succeeds even when Offline is toggled on with connectionState == .connected.</Text>
                                    </VStack>
                                    <Spacer />
                                    <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                                </HStack>
                            </NavigationLink>

                            <NavigationLink id="nav-lifecycle-uncached" destination="/lifecycle/uncached" style="buttonStyle(.plain)">
                                <HStack spacing="12" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4).contentShape(.rect)">
                                    <Image systemName="wifi.exclamationmark" style="font(.title2).foregroundStyle(.orange)" />
                                    <VStack alignment="leading" spacing="4">
                                        <Text style="font(.subheadline).bold().foregroundStyle(.primary)">Uncached Network Route — Offline Miss → Overlay</Text>
                                        <Text style="font(.caption).foregroundStyle(.secondary)">Navigates to /lifecycle/uncached. Loads online; triggers the purple overlay banner when offline without clearing state.</Text>
                                    </VStack>
                                    <Spacer />
                                    <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                                </HStack>
                            </NavigationLink>

                            <NavigationLink id="nav-lifecycle-error" destination="/lifecycle/error-503" style="buttonStyle(.plain)">
                                <HStack spacing="12" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4).contentShape(.rect)">
                                    <Image systemName="exclamationmark.octagon.fill" style="font(.title2).foregroundStyle(.red)" />
                                    <VStack alignment="leading" spacing="4">
                                        <Text style="font(.subheadline).bold().foregroundStyle(.primary)">HTTP 503 Server Error — Replace Takeover</Text>
                                        <Text style="font(.caption).foregroundStyle(.secondary)">Navigates to /lifecycle/error-503. Renders the full-screen replace error template with statusCode, Retry, and Back.</Text>
                                    </VStack>
                                    <Spacer />
                                    <Image systemName="chevron.right" style="font(.caption).bold().foregroundStyle(.tertiary)" />
                                </HStack>
                            </NavigationLink>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let lifecycleCachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Offline-Cached Route">
                <ScrollView style='navigationTitle("Offline-Cached Route")'>
                    <VStack spacing="20" style="padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)">
                        <VStack spacing="14" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                            <Text style="font(.caption2).bold().foregroundStyle(.green).padding(.horizontal, 12).padding(.vertical, 5).background(.green.opacity(0.16), in: .capsule)">PWA Offline Cache Hit</Text>
                            <Image systemName="checkmark.icloud.fill" style="font(Font.system(size: 44)).foregroundStyle(.green)" />
                            <Text style="font(.title2).bold().multilineTextAlignment(.center)">Served From Offline Cache</Text>
                            <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /lifecycle/cached was registered as an offline-cached PWA route. Even while offline mode is active, Fyre keeps connectionState == .connected and displays zero forced offline banner.</Text>
                            <Divider />
                            <VStack alignment="leading" spacing="6" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                                <HStack>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Route</Text>
                                    <Spacer />
                                    <Text style="font(.caption).monospaced().bold()">/lifecycle/cached</Text>
                                </HStack>
                                <HStack>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Connection State</Text>
                                    <Spacer />
                                    <Text style="font(.caption).monospaced().bold().foregroundStyle(.green)">.connected</Text>
                                </HStack>
                                <HStack>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Forced Offline Banner</Text>
                                    <Spacer />
                                    <Text style="font(.caption).monospaced().bold().foregroundStyle(.green)">none</Text>
                                </HStack>
                            </VStack>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let lifecycleUncachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Uncached Route">
                <ScrollView style='navigationTitle("Uncached Route")'>
                    <VStack spacing="20" style="padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)">
                        <VStack spacing="14" style="padding(24).frame(maxWidth: .infinity).background(.background, in: .rect(cornerRadius: 16, style: .continuous)).shadow(color: Color(white: 0, opacity: 0.08), radius: 14, x: 0, y: 4)">
                            <Text style="font(.caption2).bold().foregroundStyle(.blue).padding(.horizontal, 12).padding(.vertical, 5).background(.blue.opacity(0.14), in: .capsule)">Live Network Response</Text>
                            <Image systemName="globe.americas.fill" style="font(Font.system(size: 44)).foregroundStyle(.blue)" />
                            <Text style="font(.title2).bold().multilineTextAlignment(.center)">Uncached Network Route</Text>
                            <Text style="font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /lifecycle/uncached requires live connectivity. Navigate back, toggle Offline on, and open this route again to trigger an offline cache miss and inspect the overlay banner.</Text>
                            <Divider />
                            <VStack alignment="leading" spacing="6" style="padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                                <HStack>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Route</Text>
                                    <Spacer />
                                    <Text style="font(.caption).monospaced().bold()">/lifecycle/uncached</Text>
                                </HStack>
                                <HStack>
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Offline Behavior</Text>
                                    <Spacer />
                                    <Text style="font(.caption).monospaced().bold().foregroundStyle(.orange)">Cache miss → Overlay</Text>
                                </HStack>
                            </VStack>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    // MARK: - Apple Watch (watchOS) Compact OLED Fixtures

    public static let watchLifecycleAndPWAVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" presentation="replace" spacing="8" style="padding(12).frame(maxWidth: .infinity)">
                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 8).padding(.vertical, 3).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Image systemName="antenna.radiowaves.left.and.right" style="font(.title3).foregroundStyle(.purple)" />
                <Text style="font(.headline).multilineTextAlignment(.center)">Lifecycle &amp; PWA</Text>
                <ProgressView />
            </VStack>

            <HStack template="connecting" presentation="overlay" spacing="6" style="padding(.horizontal, 10).padding(.vertical, 6).background(.regularMaterial, in: .capsule)">
                <ProgressView />
                <Text style="font(.caption2).bold().foregroundStyle(.purple).lineLimit(1).minimumScaleFactor(0.75)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
            </HStack>

            <VStack template="disconnected" presentation="overlay" spacing="8" style="padding(10).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 14, style: .continuous))">
                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 8).padding(.vertical, 3).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Text style="font(.caption).bold().multilineTextAlignment(.center)">Offline Overlay</Text>
                <Text context="errorMessage" style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Not cached offline. Live state intact.</Text>
                <HStack spacing="6">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Dismiss</Button>
                </HStack>
            </VStack>

            <VStack template="error" presentation="replace" spacing="8" style="padding(12).frame(maxWidth: .infinity)">
                <Text style="font(.caption2).bold().foregroundStyle(.purple).padding(.horizontal, 8).padding(.vertical, 3).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <HStack spacing="4" style="padding(.horizontal, 8).padding(.vertical, 3).background(.red.opacity(0.18), in: .capsule)">
                    <Text style="font(.caption2).bold().foregroundStyle(.red)">HTTP</Text>
                    <Text context="statusCode" style="font(.caption2).bold().monospacedDigit().foregroundStyle(.red)">503</Text>
                </HStack>
                <Text context="errorMessage" style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Upstream server error.</Text>
                <HStack spacing="6">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Back</Button>
                </HStack>
            </VStack>
        </head>
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Lifecycle">
                <ScrollView style='navigationTitle("Lifecycle")'>
                    <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                        <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.purple.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                            <HStack spacing="6">
                                <Image systemName="antenna.radiowaves.left.and.right" style="font(.caption).foregroundStyle(.purple)" />
                                <Text style="font(.caption2).bold().foregroundStyle(.purple)">4-TIER CASCADE</Text>
                            </HStack>
                            <Text style="font(.caption2).foregroundStyle(.secondary)">1. Live &lt;head&gt; → 2. Cache → 3. Bundled → 4. Built-in</Text>
                        </VStack>

                        <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Text style="font(.caption2).bold().foregroundStyle(.blue)">LIVE STATE</Text>
                            <Text id="lifecycle-counter-value" style="font(Font.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)">0</Text>
                            <Button id="btn-lifecycle-increment" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                                <Label systemImage="plus" style="frame(maxWidth: .infinity)">
                                    <Text style="font(.caption).bold()">+1 State</Text>
                                </Label>
                            </Button>
                        </VStack>

                        <VStack alignment="leading" spacing="6" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Text style="font(.caption2).bold().foregroundStyle(.secondary)">ROUTE TESTS</Text>

                            <NavigationLink id="nav-lifecycle-cached" destination="/lifecycle/cached" style="buttonStyle(.bordered)">
                                <Label systemImage="checkmark.icloud.fill" style="frame(maxWidth: .infinity, alignment: .leading)">
                                    <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)">Cached Route</Text>
                                </Label>
                            </NavigationLink>

                            <NavigationLink id="nav-lifecycle-uncached" destination="/lifecycle/uncached" style="buttonStyle(.bordered)">
                                <Label systemImage="wifi.exclamationmark" style="frame(maxWidth: .infinity, alignment: .leading)">
                                    <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)">Uncached Route</Text>
                                </Label>
                            </NavigationLink>

                            <NavigationLink id="nav-lifecycle-error" destination="/lifecycle/error-503" style="buttonStyle(.bordered)">
                                <Label systemImage="exclamationmark.octagon.fill" style="frame(maxWidth: .infinity, alignment: .leading)">
                                    <Text style="font(.caption).lineLimit(1).minimumScaleFactor(0.8)">HTTP 503 Error</Text>
                                </Label>
                            </NavigationLink>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let watchLifecycleCachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Cached">
                <ScrollView style='navigationTitle("Cached")'>
                    <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                        <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.green.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="checkmark.icloud.fill" style="font(.title2).foregroundStyle(.green)" />
                            <Text style="font(.headline).multilineTextAlignment(.center)">Offline Cached</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Served from PWA cache with .connected state and zero offline banner.</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Text style="font(.caption2).bold().foregroundStyle(.green)">STATUS</Text>
                            <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">/lifecycle/cached</Text>
                            <Text style="font(.caption2).monospaced().foregroundStyle(.green)">connectionState: .connected</Text>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let watchLifecycleUncachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Uncached">
                <ScrollView style='navigationTitle("Uncached")'>
                    <VStack alignment="leading" spacing="10" style="padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)">
                        <VStack spacing="6" style="padding(10).frame(maxWidth: .infinity).background(.orange.opacity(0.18), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Image systemName="globe.americas.fill" style="font(.title2).foregroundStyle(.blue)" />
                            <Text style="font(.headline).multilineTextAlignment(.center)">Live Network</Text>
                            <Text style="font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)">Loaded online. Toggle Offline on to trigger a cache-miss overlay.</Text>
                        </VStack>
                        <VStack alignment="leading" spacing="4" style="padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))">
                            <Text style="font(.caption2).bold().foregroundStyle(.orange)">ROUTE</Text>
                            <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">/lifecycle/uncached</Text>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    // MARK: - Apple TV (tvOS) 10-Foot Widescreen Fixtures

    public static let tvLifecycleAndPWAVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" presentation="replace" spacing="24" style="padding(48).frame(maxWidth: 860)">
                <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 18).padding(.vertical, 8).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Image systemName="antenna.radiowaves.left.and.right" style="font(Font.system(size: 64)).foregroundStyle(.purple)" />
                <Text style="font(.title2).bold().multilineTextAlignment(.center)">Fyre Lifecycle &amp; PWA</Text>
                <ProgressView />
                <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Branded server launch template rendered via presentation=&quot;replace&quot; prior to initial body render.</Text>
            </VStack>

            <HStack template="connecting" presentation="overlay" spacing="18" style="padding(.horizontal, 28).padding(.vertical, 16).background(.regularMaterial, in: .capsule)">
                <ProgressView />
                <VStack alignment="leading" spacing="4">
                    <Text style="font(.caption).bold().foregroundStyle(.purple)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                    <Text style="font(.callout).foregroundStyle(.secondary)">Reconnecting live route...</Text>
                </VStack>
            </HStack>

            <VStack template="disconnected" presentation="overlay" spacing="20" style="padding(32).frame(maxWidth: 960).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                <HStack spacing="16">
                    <Image systemName="wifi.slash" style="font(.headline).foregroundStyle(.purple)" />
                    <Text style="font(.headline).bold()">Offline Overlay</Text>
                    <Spacer />
                    <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 16).padding(.vertical, 8).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                </HStack>
                <Text context="errorMessage" style="font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)">This route is not cached offline. Your live Apple TV screen state stays intact underneath.</Text>
                <HStack spacing="28">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Dismiss</Button>
                </HStack>
            </VStack>

            <VStack template="error" presentation="replace" spacing="24" style="padding(48).frame(maxWidth: 920)">
                <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 18).padding(.vertical, 8).background(.purple.opacity(0.18), in: .capsule)">Server &lt;head&gt; Override (Tier 1 / 2)</Text>
                <Image systemName="exclamationmark.octagon.fill" style="font(Font.system(size: 64)).foregroundStyle(.red)" />
                <HStack spacing="10" style="padding(.horizontal, 18).padding(.vertical, 8).background(.red.opacity(0.18), in: .capsule)">
                    <Text style="font(.callout).bold().foregroundStyle(.red)">HTTP</Text>
                    <Text context="statusCode" style="font(.callout).bold().monospacedDigit().foregroundStyle(.red)">503</Text>
                </HStack>
                <Text style="font(.title2).bold().multilineTextAlignment(.center)">Server Error Takeover</Text>
                <Text context="errorMessage" style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">An upstream HTTP error occurred. Returning to the app preserves your live screen state.</Text>
                <HStack spacing="28">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Back to App</Button>
                </HStack>
            </VStack>
        </head>
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Lifecycle &amp; PWA">
                <ScrollView style='navigationTitle("Lifecycle &amp; PWA")'>
                    <VStack alignment="leading" spacing="40" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
                        <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <HStack spacing="16">
                                <Image systemName="antenna.radiowaves.left.and.right" style="font(.title2).foregroundStyle(.purple)" />
                                <Text style="font(.title2).bold()">Lifecycle &amp; PWA</Text>
                                <Spacer />
                                <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 16).padding(.vertical, 8).background(.purple.opacity(0.18), in: .capsule)">VML §3.3</Text>
                            </HStack>
                            <Text style="font(.callout).foregroundStyle(.secondary)">Server &lt;head&gt; lifecycle overrides, per-origin disk cache, app-bundled fallback, and PWA offline route caching.</Text>
                        </VStack>

                        <HStack alignment="top" spacing="36" style="frame(maxWidth: .infinity, alignment: .topLeading)">
                            <VStack alignment="leading" spacing="20" style="padding(36).frame(maxWidth: .infinity, alignment: .topLeading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                                <Text style="font(.headline)">4-Tier Template Cascade</Text>
                                <Divider />
                                <HStack spacing="14">
                                    <Text style="font(.caption).bold().monospaced().foregroundStyle(.purple).padding(.horizontal, 12).padding(.vertical, 6).background(.purple.opacity(0.18), in: .capsule)">Tier 1</Text>
                                    <Text style="font(.callout).bold()">Live &lt;head&gt;</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Active server overrides</Text>
                                </HStack>
                                <HStack spacing="14">
                                    <Text style="font(.caption).bold().monospaced().foregroundStyle(.indigo).padding(.horizontal, 12).padding(.vertical, 6).background(.indigo.opacity(0.18), in: .capsule)">Tier 2</Text>
                                    <Text style="font(.callout).bold()">Disk Cache</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Per-origin persistence</Text>
                                </HStack>
                                <HStack spacing="14">
                                    <Text style="font(.caption).bold().monospaced().foregroundStyle(.orange).padding(.horizontal, 12).padding(.vertical, 6).background(.orange.opacity(0.18), in: .capsule)">Tier 3</Text>
                                    <Text style="font(.callout).bold()">App-Bundled</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Orange bundled fallback</Text>
                                </HStack>
                                <HStack spacing="14">
                                    <Text style="font(.caption).bold().monospaced().foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6).background(.quaternary, in: .capsule)">Tier 4</Text>
                                    <Text style="font(.callout).bold()">Built-in</Text>
                                    <Spacer />
                                    <Text style="font(.caption).foregroundStyle(.secondary)">Minimal SwiftUI safety net</Text>
                                </HStack>
                            </VStack>

                            <VStack alignment="center" spacing="24" style="padding(36).frame(maxWidth: .infinity).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                                <Text style="font(.headline)">Live Screen State</Text>
                                <Text id="lifecycle-counter-value" style="font(Font.system(size: 88, weight: .semibold, design: .rounded)).monospacedDigit()">0</Text>
                                <Text style="font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)">Increment before offline overlay or HTTP 503 replace takeover to confirm live state persists.</Text>
                                <Button id="btn-lifecycle-increment" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule)">
                                    <Label systemImage="plus">
                                        <Text>Increment State</Text>
                                    </Label>
                                </Button>
                            </VStack>
                        </HStack>

                        <VStack alignment="leading" spacing="24" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: .rect(cornerRadius: 28, style: .continuous))">
                            <Text style="font(.headline)">Route &amp; Recovery Tests</Text>

                            <HStack spacing="28" style="frame(maxWidth: .infinity)">
                                <NavigationLink id="nav-lifecycle-cached" destination="/lifecycle/cached" style="buttonStyle(.bordered)">
                                    <Label systemImage="checkmark.icloud.fill">
                                        <Text>PWA Cached Route (Offline OK)</Text>
                                    </Label>
                                </NavigationLink>

                                <NavigationLink id="nav-lifecycle-uncached" destination="/lifecycle/uncached" style="buttonStyle(.bordered)">
                                    <Label systemImage="wifi.exclamationmark">
                                        <Text>Uncached Route (Offline Overlay)</Text>
                                    </Label>
                                </NavigationLink>

                                <NavigationLink id="nav-lifecycle-error" destination="/lifecycle/error-503" style="buttonStyle(.bordered)">
                                    <Label systemImage="exclamationmark.octagon.fill">
                                        <Text>HTTP 503 Error (Replace)</Text>
                                    </Label>
                                </NavigationLink>
                            </HStack>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let tvLifecycleCachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Offline-Cached Route">
                <ScrollView style='navigationTitle("Offline-Cached Route")'>
                    <VStack alignment="center" spacing="40" style="padding(.horizontal, 60).padding(.vertical, 60).frame(maxWidth: .infinity)">
                        <VStack alignment="center" spacing="28" style="padding(48).frame(maxWidth: 960).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                            <Text style="font(.caption).bold().foregroundStyle(.green).padding(.horizontal, 18).padding(.vertical, 8).background(.green.opacity(0.18), in: .capsule)">PWA Offline Cache Hit</Text>
                            <Image systemName="checkmark.icloud.fill" style="font(Font.system(size: 64)).foregroundStyle(.green)" />
                            <Text style="font(.title2).bold().multilineTextAlignment(.center)">Served From Offline Cache</Text>
                            <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /lifecycle/cached succeeded from the PWA offline cache with connectionState == .connected and zero forced offline banner.</Text>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    public static let tvLifecycleUncachedVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <NavigationStack id="lifecycle-nav" navigationTitle="Uncached Route">
                <ScrollView style='navigationTitle("Uncached Route")'>
                    <VStack alignment="center" spacing="40" style="padding(.horizontal, 60).padding(.vertical, 60).frame(maxWidth: .infinity)">
                        <VStack alignment="center" spacing="28" style="padding(48).frame(maxWidth: 960).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusable(true)">
                            <Text style="font(.caption).bold().foregroundStyle(.blue).padding(.horizontal, 18).padding(.vertical, 8).background(.blue.opacity(0.18), in: .capsule)">Live Network Response</Text>
                            <Image systemName="globe.americas.fill" style="font(Font.system(size: 64)).foregroundStyle(.blue)" />
                            <Text style="font(.title2).bold().multilineTextAlignment(.center)">Uncached Network Route</Text>
                            <Text style="font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)">Route /lifecycle/uncached requires live network access. Press Back, toggle Offline on, and open this route again to trigger the offline cache-miss overlay.</Text>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """
}

import Foundation
import Synchronization
import FyreBridge

/// Registers the starter app's VML §3.1/§3.3 routes, app-bundled and server-delivered `<head>`
/// lifecycle templates, declarative `<FontFace>`, offline-cached vs uncached PWA routes,
/// HTTP 503 failing route, and interactive button/input event handlers.
enum StarterRoutes {
    static let homeURL: URL = URL(string: "fyre://starter/")!
    static let uncachedURL: URL = URL(string: "fyre://starter/uncached-orders")!
    static let errorURL: URL = URL(string: "fyre://starter/server-error")!

    /// App-bundled VML §3.3 `<head>` lifecycle templates packed into the SwiftUI app binary.
    /// Used on a fresh install with no network before any server `<head>` has ever been downloaded.
    static let bundledLifecycleVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" presentation="replace" spacing="14" style="padding(28)">
                <Image systemName="flame.fill" style="font(.system(size: 44)).foregroundStyle(.orange)" />
                <Text style="font(.title2).bold()">Fyre Starter</Text>
                <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.15), in: .capsule)">
                    App-Bundled Template (Tier 3)
                </Text>
                <ProgressView />
            </VStack>

            <VStack template="connecting" spacing="12" style="padding(28)">
                <ProgressView />
                <Text style="font(.headline)">Connecting to Server…</Text>
                <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.15), in: .capsule)">
                    App-Bundled Template (Tier 3)
                </Text>
            </VStack>

            <VStack template="disconnected" spacing="14" style="padding(28)">
                <Image systemName="wifi.slash" style="font(.system(size: 40)).foregroundStyle(.orange)" />
                <Text style="font(.title3).bold()">You're Offline</Text>
                <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.15), in: .capsule)">
                    App-Bundled Fallback (Tier 3 — Pre-First-Connect)
                </Text>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)">
                    Check your connection and try again.
                </Text>
                <Button action="retry" style="buttonStyle(.borderedProminent)">Try Again</Button>
            </VStack>

            <VStack template="error" spacing="14" style="padding(28)">
                <Image systemName="exclamationmark.triangle.fill" style="font(.system(size: 40)).foregroundStyle(.red)" />
                <Text style="font(.title3).bold()">Something Went Wrong</Text>
                <Text style="font(.caption).bold().foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.15), in: .capsule)">
                    App-Bundled Fallback (Tier 3)
                </Text>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)">
                    Unable to load this screen.
                </Text>
                <HStack spacing="10">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Go Back</Button>
                </HStack>
            </VStack>
        </head>
    </vml>
    """

    private struct AppState: Sendable {
        var count: Int = 0
        var name: String = "Fyre"
    }

    static func register(on host: LocalVMLMockHost) {
        let state = Mutex(AppState())

        // 1. Offline-cached home route (simulating PWA Service Worker cache after initial load)
        //    carrying server <head> lifecycle template overrides & <FontFace>.
        host.registerRoute("/", vml: homeVML)

        // 2. Offline-cached RFC 9110 Accept-negotiated dynamic route tailored to FyreClientProfile.
        //    Works even when Offline mode is active (PWA Service Worker cache hit!).
        host.registerDynamicOfflineCachedRoute("/profile") { _, acceptHeader, parsed in
            let currentName = state.withLock { $0.name }
            return profileVML(
                name: currentName,
                profile: parsed.profile,
                acceptHeader: acceptHeader
            )
        }

        // 3. Uncached dynamic route (succeeds online, fails with offline cache miss when Offline).
        host.registerRoute("/uncached-orders", vml: uncachedOrdersVML)

        // 4. Failing HTTP 503 route demonstrating live `context="errorMessage"` & `context="statusCode"`.
        host.registerFailingRoute(
            "/server-error",
            statusCode: 503,
            message: "Upstream database temporarily unavailable (simulated 503).",
            isOffline: false
        )

        // 5. Interactive button activation & controlled TextField event handling via atomic RenderOps.
        host.onInput { host, tabID, event in
            guard let root = host.currentRoot(for: tabID) else { return }

            switch event {
            case let .activate(nodeID):
                guard let elementID = elementID(for: nodeID, in: root) else { return }
                let nextCount: Int?
                switch elementID {
                case "btn-increment":
                    nextCount = state.withLock { s in
                        s.count += 1
                        return s.count
                    }
                case "btn-reset":
                    nextCount = state.withLock { s in
                        s.count = 0
                        return s.count
                    }
                default:
                    nextCount = nil
                }
                if let nextCount,
                   let textID = firstTextChildID(ofElementID: "counter-value", in: root)
                {
                    host.emitOps(tabID: tabID, ops: [.setText(nodeID: textID, text: "\(nextCount)")])
                }

            case let .editControl(nodeID, .text(value, _, _)):
                guard elementID(for: nodeID, in: root) == "input-name" else { return }
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedName = trimmed.isEmpty ? "World" : trimmed
                state.withLock { $0.name = resolvedName }
                var ops: [RenderOp] = [.setAttribute(nodeID: nodeID, name: "value", value: value)]
                if let textID = firstTextChildID(ofElementID: "greeting-text", in: root) {
                    ops.append(.setText(nodeID: textID, text: "Hello, \(resolvedName)!"))
                }
                host.emitOps(tabID: tabID, ops: ops)

            default:
                break
            }
        }
    }

    // MARK: - VML Documents

    private static let homeVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <FontFace
                family="StarterDisplay"
                src="https://raw.githubusercontent.com/google/fonts/main/ofl/playfairdisplay/PlayfairDisplay%5Bwght%5D.ttf"
                weight="bold"
                fontStyle="normal"
                display="swap"
            />

            <VStack template="launch" presentation="replace" spacing="14" style="padding(28)">
                <Image systemName="sparkles" style="font(.system(size: 44)).foregroundStyle(.purple)" />
                <Text style="font(.title2).bold()">Fyre Starter</Text>
                <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 4).background(.purple.opacity(0.16), in: .capsule)">
                    Server &lt;head&gt; Override (Tier 1 / 2)
                </Text>
                <ProgressView />
            </VStack>

            <HStack template="connecting" presentation="overlay" spacing="10" style="padding(.horizontal, 14).padding(.vertical, 10).background(.regularMaterial, in: .capsule).shadow(radius: 4)">
                <ProgressView />
                <Text style="font(.caption).bold()">Reconnecting to server…</Text>
                <Text style="font(.caption2).foregroundStyle(.purple)">Server &lt;head&gt;</Text>
            </HStack>

            <HStack template="disconnected" presentation="overlay" spacing="10" style="padding(.horizontal, 14).padding(.vertical, 10).background(.regularMaterial, in: .rect(cornerRadius: 12, style: .continuous)).shadow(radius: 4)">
                <Image systemName="wifi.slash" style="foregroundStyle(.orange)" />
                <VStack alignment="leading" spacing="2">
                    <Text style="font(.caption).bold()">Offline — Server &lt;head&gt; Overlay</Text>
                    <Text context="errorMessage" style="font(.caption2).foregroundStyle(.secondary)">
                        Live content stays intact underneath.
                    </Text>
                </VStack>
                <Spacer />
                <Button action="retry" style="buttonStyle(.bordered).controlSize(.small)">Retry</Button>
                <Button action="back" style="buttonStyle(.plain).controlSize(.small)">Dismiss</Button>
            </HStack>

            <VStack template="error" presentation="replace" spacing="14" style="padding(28)">
                <Image systemName="exclamationmark.octagon.fill" style="font(.system(size: 44)).foregroundStyle(.red)" />
                <Text style="font(.title3).bold()">Server &lt;head&gt; Error Takeover</Text>
                <HStack spacing="8">
                    <Text style="font(.caption).bold().foregroundStyle(.purple).padding(.horizontal, 10).padding(.vertical, 4).background(.purple.opacity(0.16), in: .capsule)">
                        presentation="replace"
                    </Text>
                    <Text context="statusCode" style="font(.caption).bold().monospaced().foregroundStyle(.red).padding(.horizontal, 10).padding(.vertical, 4).background(.red.opacity(0.16), in: .capsule)">
                        Error
                    </Text>
                </HStack>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)">
                    An unexpected error occurred while loading this page.
                </Text>
                <HStack spacing="10">
                    <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
                    <Button action="back" style="buttonStyle(.bordered)">Back to App</Button>
                </HStack>
            </VStack>
        </head>
        <body>
            <NavigationStack>
                <ScrollView style='navigationTitle("Fyre Starter")'>
                    <VStack spacing="18" style="padding(24)">
                        <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style='font(.custom("StarterDisplay", size: 30)).foregroundStyle(.primary)'>
                                Welcome to FyreSwiftUI
                            </Text>
                            <Text id="greeting-text" style="font(.headline).foregroundStyle(.blue)">Hello, Fyre!</Text>
                        </VStack>

                        <TextField
                            id="input-name"
                            prompt="Enter your name"
                            value="Fyre"
                            style="textFieldStyle(.roundedBorder)"
                        />

                        <VStack spacing="12" style="padding(18).frame(maxWidth: .infinity).background(.quinary, in: .rect(cornerRadius: 16, style: .continuous))">
                            <Text id="counter-value" style="font(.largeTitle).bold().monospacedDigit()">0</Text>
                            <HStack spacing="12">
                                <Button id="btn-increment" style="buttonStyle(.borderedProminent)">
                                    <Label systemImage="plus">
                                        <Text>Increment</Text>
                                    </Label>
                                </Button>
                                <Button id="btn-reset" role="destructive" style="buttonStyle(.bordered)">
                                    <Text>Reset</Text>
                                </Button>
                            </HStack>
                        </VStack>

                        <Divider />

                        <VStack alignment="leading" spacing="10" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style="font(.caption).bold().foregroundStyle(.secondary)">
                                PWA &amp; LIFECYCLE ROUTES
                            </Text>

                            <NavigationLink id="nav-profile" destination="/profile" style="buttonStyle(.bordered)">
                                <Label systemImage="person.crop.circle">
                                    <Text>Client Profile (PWA Offline-Cached)</Text>
                                </Label>
                            </NavigationLink>

                            <NavigationLink id="nav-uncached" destination="/uncached-orders" style="buttonStyle(.bordered)">
                                <Label systemImage="tray.and.arrow.down">
                                    <Text>Uncached Route (Offline Miss → Overlay)</Text>
                                </Label>
                            </NavigationLink>

                            <NavigationLink id="nav-error" destination="/server-error" style="buttonStyle(.bordered)">
                                <Label systemImage="exclamationmark.triangle">
                                    <Text>Trigger HTTP 503 (Replace Error Cover)</Text>
                                </Label>
                            </NavigationLink>
                        </VStack>
                    </VStack>
                </ScrollView>
            </NavigationStack>
        </body>
    </vml>
    """

    private static let uncachedOrdersVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head />
        <body>
            <ScrollView style='navigationTitle("Recent Orders")'>
                <VStack alignment="leading" spacing="14" style="padding(24).frame(maxWidth: .infinity, alignment: .leading)">
                    <Text style="font(.title2).bold()">Loaded From Network</Text>
                    <Text style="font(.subheadline).foregroundStyle(.secondary)">
                        This route is NOT in the offline PWA cache. Toggle Offline on in the simulator bar below, go Back, and open this route again to watch the Server &lt;head&gt; disconnected overlay appear without losing your home state.
                    </Text>
                </VStack>
            </ScrollView>
        </body>
    </vml>
    """

    private static func profileVML(
        name: String,
        profile: FyreClientProfile,
        acceptHeader: String
    ) -> String {
        let escapedName = escapeXML(name)
        let escapedPlatform = escapeXML("\(profile.target.displayName) \(profile.osVersion)")
        let escapedAppearance = escapeXML("\(profile.colorScheme.rawValue) / \(profile.orientation.rawValue)")
        let escapedInput = escapeXML("\(profile.input.rawValue) / \(profile.dynamicType)")
        let escapedLocale = escapeXML("\(profile.locale) (\(profile.timeZone))")
        let escapedHeader = escapeXML(acceptHeader)

        return """
        <!doctype swiftui+vml>
        <vml>
            <head />
            <body>
                <ScrollView style='navigationTitle("Client Profile")'>
                    <VStack alignment="leading" spacing="16" style="padding(24).frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.title2).bold()">Negotiated for \(escapedName)</Text>
                        <Text style="font(.subheadline).foregroundStyle(.secondary)">
                            Served from the PWA offline-cached route using the live RFC 9110 Accept header — works even when Offline mode is toggled on.
                        </Text>

                        <VStack alignment="leading" spacing="8" style="padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 12, style: .continuous))">
                            <Text style="font(.callout)">Platform: \(escapedPlatform)</Text>
                            <Text style="font(.callout)">Appearance: \(escapedAppearance)</Text>
                            <Text style="font(.callout)">Input &amp; Type: \(escapedInput)</Text>
                            <Text style="font(.callout)">Locale: \(escapedLocale)</Text>
                        </VStack>

                        <VStack alignment="leading" spacing="6">
                            <Text style="font(.caption).bold().foregroundStyle(.secondary)">Raw Accept Header</Text>
                            <Text style="font(.caption2).monospaced().foregroundStyle(.secondary).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quinary, in: .rect(cornerRadius: 10, style: .continuous))">\(escapedHeader)</Text>
                        </VStack>
                    </VStack>
                </ScrollView>
            </body>
        </vml>
        """
    }

    // MARK: - Iterative Tree & XML Helpers

    private static func elementID(for targetID: FyreNodeID, in root: FyreSubtreeNode) -> String? {
        var stack: [FyreSubtreeNode] = [root]
        while let node = stack.popLast() {
            if node.id == targetID {
                return node.attributes["id"]
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    private static func firstTextChildID(ofElementID elementID: String, in root: FyreSubtreeNode) -> FyreNodeID? {
        var stack: [FyreSubtreeNode] = [root]
        while let node = stack.popLast() {
            if node.kind == .element && node.attributes["id"] == elementID {
                return node.children.first(where: { $0.kind == .text })?.id
            }
            for child in node.children.reversed() {
                stack.append(child)
            }
        }
        return nil
    }

    private static func escapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

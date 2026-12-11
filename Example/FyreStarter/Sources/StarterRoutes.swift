import Foundation
import Synchronization
import FyreBridge

/// Registers the starter app's VML §3.1/§3.3 routes, app-bundled and server-delivered `<head>`
/// lifecycle templates, declarative `<FontFace>`, offline-cached RFC 9110 `Accept`-negotiated
/// dynamic route, and interactive button/input event handlers.
enum StarterRoutes {
    static let homeURL: URL = URL(string: "fyre://starter/")!

    /// App-bundled VML §3.3 `<head>` lifecycle templates rendered before a server `<head>`
    /// override is received or cached for an origin.
    static let bundledLifecycleVML: String = """
    <!doctype swiftui+vml>
    <vml>
        <head>
            <VStack template="launch" spacing="12" style="padding(24)">
                <Image systemName="flame.fill" style="font(.largeTitle).foregroundStyle(.orange)" />
                <Text style="font(.headline)">Fyre Starter</Text>
                <ProgressView />
            </VStack>

            <VStack template="connecting" spacing="12" style="padding(24)">
                <ProgressView />
                <Text style="font(.subheadline).foregroundStyle(.secondary)">Connecting…</Text>
            </VStack>

            <VStack template="disconnected" spacing="12" style="padding(24)">
                <Image systemName="wifi.slash" style="font(.largeTitle).foregroundStyle(.orange)" />
                <Text style="font(.headline)">You're Offline</Text>
                <Text style="font(.subheadline).foregroundStyle(.secondary)">
                    Check your connection and try again.
                </Text>
                <Button action="retry" style="buttonStyle(.borderedProminent)">Try Again</Button>
            </VStack>

            <VStack template="error" spacing="12" style="padding(24)">
                <Image systemName="exclamationmark.triangle.fill" style="font(.largeTitle).foregroundStyle(.red)" />
                <Text style="font(.headline)">Something Went Wrong</Text>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary)">
                    Unable to load this screen.
                </Text>
                <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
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

        // 1. Offline-cached home route with <head> <FontFace> & server lifecycle template overrides.
        host.registerOfflineCachedRoute("/", vml: homeVML)

        // 2. Offline-cached RFC 9110 Accept-negotiated dynamic route tailored to FyreClientProfile.
        host.registerDynamicOfflineCachedRoute("/profile") { _, acceptHeader, parsed in
            let currentName = state.withLock { $0.name }
            return profileVML(
                name: currentName,
                profile: parsed.profile,
                acceptHeader: acceptHeader
            )
        }

        // 3. Interactive button activation & controlled TextField event handling via atomic RenderOps.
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
                src="https://fonts.gstatic.com/s/playfairdisplay/v37/nuFvD-vYSZviVYUb_rj3ij__anPXJzDwcbmjWBN2PKeiunDXbtM.ttf"
                weight="bold"
                fontStyle="normal"
                display="swap"
            />

            <HStack template="disconnected" presentation="overlay" spacing="12" style="padding(12).background(.regularMaterial, in: .rect(cornerRadius: 12, style: .continuous))">
                <Image systemName="wifi.slash" style="foregroundStyle(.orange)" />
                <Text style="font(.caption).bold()">Offline — showing cached content</Text>
                <Spacer />
                <Button action="retry" style="buttonStyle(.bordered)">Try Again</Button>
            </HStack>

            <VStack template="error" presentation="replace" spacing="12" style="padding(24)">
                <Image systemName="exclamationmark.triangle.fill" style="font(.largeTitle).foregroundStyle(.red)" />
                <Text style="font(.headline)">Unable to Load Fyre Starter</Text>
                <Text context="errorMessage" style="font(.subheadline).foregroundStyle(.secondary)">
                    An unexpected error occurred while loading this page.
                </Text>
                <Button action="retry" style="buttonStyle(.borderedProminent)">Retry</Button>
            </VStack>
        </head>
        <body>
            <NavigationStack>
                <ScrollView style='navigationTitle("Fyre Starter")'>
                    <VStack spacing="20" style="padding(24)">
                        <VStack alignment="leading" spacing="6" style="frame(maxWidth: .infinity, alignment: .leading)">
                            <Text style='font(.custom("StarterDisplay", size: 28)).foregroundStyle(.primary)'>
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

                        <VStack spacing="12" style="padding(20).frame(maxWidth: .infinity).background(.quinary, in: .rect(cornerRadius: 16, style: .continuous))">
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

                        <NavigationLink id="nav-profile" destination="/profile" style="buttonStyle(.bordered)">
                            <Label systemImage="person.crop.circle">
                                <Text>Inspect Negotiated Accept Profile</Text>
                            </Label>
                        </NavigationLink>
                    </VStack>
                </ScrollView>
            </NavigationStack>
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
            <head></head>
            <body>
                <ScrollView style='navigationTitle("Client Profile")'>
                    <VStack alignment="leading" spacing="16" style="padding(24).frame(maxWidth: .infinity, alignment: .leading)">
                        <Text style="font(.title2).bold()">Negotiated for \(escapedName)</Text>
                        <Text style="font(.subheadline).foregroundStyle(.secondary)">
                            Served dynamically from the live RFC 9110 Accept header synchronized by FyreView.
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

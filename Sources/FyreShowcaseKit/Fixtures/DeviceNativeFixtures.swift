import Foundation
import FyreBridge

/// Live interactive state for the RFC 9110 `Accept`-negotiated Device Native showcase screen.
public struct DeviceNativeShowcaseState: Sendable, Equatable {
    // visionOS 3D scene state
    public var visionPaletteIndex: Int = 0
    public var visionMetallic: Bool = true
    public var visionRotationDegrees: Int = 0
    public var visionFormationIndex: Int = 0
    public var visionTappedEntity: String = "Tap any 3D shape in space"
    public var visionFocusedEntityID: String? = nil
    public var visionImmersiveOpen: Bool = false

    // macOS multi-pane workspace state
    public var macWorkspaceMode: String = "Studio"
    public var macShortcutHits: Int = 0
    public var macPastedPreview: String = "Copy any text and press Paste"
    public var macSelectedParam: String? = "target"

    // iOS / iPadOS adaptive state
    public var iosAccentHex: String = "#007AFF"
    public var iosSelectedDates: [String] = ["2026-12-10", "2026-12-15"]
    public var iosItems: [String] = [
        "Dynamic Island Live Sync",
        "ProMotion 120Hz Diffs",
        "CoreHaptics Feedback",
        "Adaptive Split View",
    ]

    // watchOS crown & dictation state
    public var watchCrownValue: Double = 64
    public var watchQuickNote: String = "Tap above to dictate or scribble"

    // tvOS Siri Remote focus shelf state
    public var tvSelectedCardID: String = "spatial"

    public init() {}
}

extension ShowcaseFixtures {
    public static let visionVolumePath = "/vision/volume"
    public static let visionImmersivePath = "/vision/immersive"

    public static var visionVolumeURL: URL { previewURL(path: visionVolumePath) }
    public static var visionImmersiveURL: URL { previewURL(path: visionImmersivePath) }

    /// Generates device-native SwiftUI VML by parsing the client's RFC 9110
    /// `Accept: text/swiftui+vml; target=<platform>; ...` header.
    ///
    /// Every device family receives a distinct VML view tree utilizing views and modifiers
    /// exclusive to that platform, along with live runtime environment values (orientation,
    /// size classes, color-scheme, Dynamic Type, locale, RTL direction, timezone, spatial mode).
    public static func deviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState = DeviceNativeShowcaseState()
    ) -> String {
        switch parsed.profile.target {
        case .visionos:
            return visionOSDeviceNativeVML(acceptHeader: acceptHeader, parsed: parsed, state: state)
        case .macos:
            return macOSDeviceNativeVML(acceptHeader: acceptHeader, parsed: parsed, state: state)
        case .ios, .ipados:
            return iOSDeviceNativeVML(acceptHeader: acceptHeader, parsed: parsed, state: state)
        case .watchos:
            return watchOSDeviceNativeVML(acceptHeader: acceptHeader, parsed: parsed, state: state)
        case .tvos:
            return tvOSDeviceNativeVML(acceptHeader: acceptHeader, parsed: parsed, state: state)
        }
    }

    // MARK: - visionOS (RealityView 3D, Ornament, GlassBackgroundEffect, Volume & Immersive Launchers)

    private static func visionPalette(index: Int) -> (name: String, primary: String, secondary: String, accent: String, fourth: String) {
        switch abs(index) % 4 {
        case 1:
            return ("Solar Gold", "#F59E0B", "#FB7185", "#F97316", "#FDE047")
        case 2:
            return ("Emerald Pulse", "#10B981", "#14B8A6", "#22C55E", "#34D399")
        case 3:
            return ("Crimson Alloy", "#EF4444", "#E2E8F0", "#F43F5E", "#94A3B8")
        default:
            return ("Neon Spatial", "#38BDF8", "#A855F7", "#F97316", "#22C55E")
        }
    }

    private static func visionFormationName(index: Int) -> String {
        switch abs(index) % 3 {
        case 1: return "Tower"
        case 2: return "Ring"
        default: return "Orbital"
        }
    }

    private static func visionOSDeviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState
    ) -> String {
        let profile = parsed.profile
        let palette = visionPalette(index: state.visionPaletteIndex)
        let formationName = visionFormationName(index: state.visionFormationIndex)
        let rot = state.visionRotationDegrees
        let metal = state.visionMetallic ? "true" : "false"
        let roughness = state.visionMetallic ? "0.18" : "0.52"
        let spatialMode = profile.spatial?.rawValue ?? "window"

        let cubeScale = state.visionFocusedEntityID == "dn-3d-cube" ? "1.24" : "1.0"
        let sphereScale = state.visionFocusedEntityID == "dn-3d-sphere" ? "1.24" : "1.0"
        let cylScale = state.visionFocusedEntityID == "dn-3d-cylinder" ? "1.24" : "1.0"
        let coneScale = state.visionFocusedEntityID == "dn-3d-cone" ? "1.24" : "1.0"

        let (cubePos, spherePos, cylPos, conePos): ((String, String, String), (String, String, String), (String, String, String), (String, String, String))
        switch abs(state.visionFormationIndex) % 3 {
        case 1: // Tower
            cubePos = ("0.0", "-0.06", "0.0")
            spherePos = ("0.0", "0.06", "0.0")
            cylPos = ("-0.16", "0.0", "0.04")
            conePos = ("0.16", "0.0", "0.04")
        case 2: // Ring
            cubePos = ("-0.17", "0.03", "0.04")
            spherePos = ("0.0", "0.08", "-0.04")
            cylPos = ("0.17", "0.03", "0.04")
            conePos = ("0.0", "-0.08", "0.06")
        default: // Orbital
            cubePos = ("-0.15", "0.01", "0.02")
            spherePos = ("0.0", "0.04", "0.0")
            cylPos = ("0.15", "0.01", "0.02")
            conePos = ("0.0", "-0.09", "0.06")
        }

        let immersiveBtnTitle = state.visionImmersiveOpen ? "Exit Immersive Space" : "Enter Immersive Space"
        let escapedHeader = xmlEscape(acceptHeader)
        let escapedStatus = xmlEscape(state.visionTappedEntity)

        return """
        <VStack id="dn-vision-root" spacing="0" style="ornament(attachmentAnchor: .scene(.bottom), ornament: visionOrnament)">
          <HStack template="visionOrnament" spacing="12" style="padding(.horizontal, 18).padding(.vertical, 10).glassBackgroundEffect(in: .capsule)">
            <Button id="btn-dn-vision-palette" style="buttonStyle(.borderedProminent)">
              <Label systemImage="paintpalette.fill">
                <Text>\(xmlEscape(palette.name))</Text>
              </Label>
            </Button>
            <Button id="btn-dn-vision-rotate" style="buttonStyle(.bordered)">
              <Label systemImage="rotate.3d">
                <Text>Rotate (\(rot)°)</Text>
              </Label>
            </Button>
            <Button id="btn-dn-vision-formation" style="buttonStyle(.bordered)">
              <Label systemImage="cube.transparent">
                <Text>\(formationName)</Text>
              </Label>
            </Button>
            <Button id="btn-dn-vision-metallic" style="buttonStyle(.bordered)">
              <Label systemImage="sparkles">
                <Text>\(state.visionMetallic ? "Metallic" : "Matte")</Text>
              </Label>
            </Button>
          </HStack>

          <ScrollView id="dn-vision-scroll">
            <VStack alignment="leading" spacing="18" style="padding(24).frame(maxWidth: 820).frame(maxWidth: .infinity)">
              <HStack alignment="center" spacing="12">
                <VStack alignment="leading" spacing="4">
                  <Text style="font(.title2).bold()">visionOS Spatial VML Scene</Text>
                  <Text style="font(.subheadline).foregroundStyle(.secondary)">Negotiated via Accept: text/swiftui+vml; target=visionos; spatial=\(xmlEscape(spatialMode))</Text>
                </VStack>
                <Spacer />
                <Text style="font(.caption).bold().foregroundStyle(.cyan).padding(.horizontal, 12).padding(.vertical, 6).background(.cyan.opacity(0.16), in: .capsule)">spatial=\(xmlEscape(spatialMode))</Text>
              </HStack>

              <VStack alignment="leading" spacing="12" style="padding(18).glassBackgroundEffect(in: .rect(cornerRadius: 24))">
                <HStack>
                  <Label systemImage="arkit" style="font(.headline)">
                    <Text>Live VML &lt;RealityView&gt; Stage</Text>
                  </Label>
                  <Spacer />
                  <Text id="dn-vision-status" style="font(.caption).foregroundStyle(.secondary)">\(escapedStatus)</Text>
                </HStack>

                <RealityView id="dn-vision-reality" style="frame(maxWidth: .infinity, minHeight: 240, maxHeight: 260)">
                  <Box id="dn-3d-cube" width="0.11" height="0.11" depth="0.11" cornerRadius="0.018" color="\(palette.primary)" metallic="\(metal)" roughness="\(roughness)" x="\(cubePos.0)" y="\(cubePos.1)" z="\(cubePos.2)" rotationX="18" rotationY="\(rot + 25)" scale="\(cubeScale)" />
                  <Sphere id="dn-3d-sphere" radius="0.068" color="\(palette.secondary)" metallic="\(metal)" roughness="\(roughness)" x="\(spherePos.0)" y="\(spherePos.1)" z="\(spherePos.2)" rotationY="\(rot)" scale="\(sphereScale)" />
                  <Cylinder id="dn-3d-cylinder" height="0.13" radius="0.044" color="\(palette.accent)" metallic="\(metal)" roughness="\(roughness)" x="\(cylPos.0)" y="\(cylPos.1)" z="\(cylPos.2)" rotationZ="12" rotationY="\(rot)" scale="\(cylScale)" />
                  <Cone id="dn-3d-cone" height="0.11" radius="0.052" color="\(palette.fourth)" metallic="\(metal)" roughness="\(roughness)" x="\(conePos.0)" y="\(conePos.1)" z="\(conePos.2)" rotationY="\(rot)" scale="\(coneScale)" />
                </RealityView>

                <HStack spacing="12">
                  <Button id="btn-dn-vision-open-volume" style="buttonStyle(.borderedProminent)">
                    <Label systemImage="cube.fill">
                      <Text>Open 3D Volumetric Window</Text>
                    </Label>
                  </Button>
                  <Button id="btn-dn-vision-toggle-immersive" style="buttonStyle(.bordered)">
                    <Label systemImage="visionpro.fill">
                      <Text>\(immersiveBtnTitle)</Text>
                    </Label>
                  </Button>
                </HStack>
              </VStack>

              \(acceptTelemetryCardVML(acceptHeader: escapedHeader, profile: profile, compact: false))
            </VStack>
          </ScrollView>
        </VStack>
        """
    }

    /// VML served to the visionOS `WindowGroup(.volumetric)` scene (`spatial=volume`).
    public static func visionVolumeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        rotationDegrees: Int = 25,
        paletteIndex: Int = 0
    ) -> String {
        let palette = visionPalette(index: paletteIndex)
        let spatial = parsed.profile.spatial?.rawValue ?? "volume"
        return """
        <VStack id="dn-volume-root" spacing="0" style="ornament(attachmentAnchor: .scene(.bottom), ornament: volumeControls)">
          <HStack template="volumeControls" spacing="12" style="padding(.horizontal, 16).padding(.vertical, 10).glassBackgroundEffect(in: .capsule)">
            <Text style="font(.caption).bold().foregroundStyle(.cyan)">spatial=\(xmlEscape(spatial))</Text>
            <Button id="btn-vol-rotate" style="buttonStyle(.borderedProminent)">
              <Label systemImage="rotate.3d">
                <Text>Spin (\(rotationDegrees)°)</Text>
              </Label>
            </Button>
            <Button id="btn-vol-palette" style="buttonStyle(.bordered)">
              <Label systemImage="paintpalette.fill">
                <Text>\(xmlEscape(palette.name))</Text>
              </Label>
            </Button>
          </HStack>

          <RealityView id="dn-volume-reality" style="frame(maxWidth: .infinity, maxHeight: .infinity)">
            <Box id="vol-cube" width="0.16" height="0.16" depth="0.16" cornerRadius="0.025" color="\(palette.primary)" metallic="true" roughness="0.15" x="0" y="0" z="0" rotationX="22" rotationY="\(rotationDegrees)" />
            <Sphere id="vol-orb-a" radius="0.055" color="\(palette.secondary)" metallic="true" roughness="0.12" x="-0.17" y="0.09" z="0.04" />
            <Sphere id="vol-orb-b" radius="0.055" color="\(palette.accent)" metallic="true" roughness="0.12" x="0.17" y="-0.08" z="-0.04" />
            <Cone id="vol-spire" height="0.13" radius="0.055" color="\(palette.fourth)" metallic="true" roughness="0.2" x="0" y="0.16" z="0" rotationY="\(rotationDegrees)" />
          </RealityView>
        </VStack>
        """
    }

    /// VML served to the visionOS `ImmersiveSpace` scene (`spatial=immersive`).
    public static func visionImmersiveVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        paletteIndex: Int = 0
    ) -> String {
        let palette = visionPalette(index: paletteIndex)
        return """
        <RealityView id="dn-immersive-reality">
          <Sphere id="imm-sun" radius="0.24" color="\(palette.primary)" metallic="true" roughness="0.16" x="0.0" y="1.45" z="-2.1" />
          <Box id="imm-node-1" width="0.18" height="0.18" depth="0.18" cornerRadius="0.03" color="\(palette.secondary)" metallic="true" roughness="0.2" x="-0.85" y="1.55" z="-1.85" rotationX="20" rotationY="35" />
          <Cylinder id="imm-node-2" height="0.26" radius="0.08" color="\(palette.accent)" metallic="true" roughness="0.2" x="0.85" y="1.35" z="-1.85" rotationZ="18" />
          <Cone id="imm-node-3" height="0.24" radius="0.11" color="\(palette.fourth)" metallic="true" roughness="0.2" x="0.0" y="2.05" z="-2.25" />
          <Sphere id="imm-node-4" radius="0.11" color="\(palette.secondary)" metallic="false" roughness="0.3" x="-0.45" y="1.05" z="-1.6" />
          <Sphere id="imm-node-5" radius="0.11" color="\(palette.accent)" metallic="false" roughness="0.3" x="0.48" y="1.85" z="-1.65" />
        </RealityView>
        """
    }

    // MARK: - macOS (HSplitView + VSplitView Studio, Table, PasteButton, Keyboard Shortcuts)

    private static func macOSDeviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState
    ) -> String {
        let profile = parsed.profile
        let escapedHeader = xmlEscape(acceptHeader)
        let selectedParam = state.macSelectedParam ?? "target"

        let studioStyle = state.macWorkspaceMode == "Studio" ? "buttonStyle(.borderedProminent)" : "buttonStyle(.bordered)"
        let inspectorStyle = state.macWorkspaceMode == "Inspector" ? "buttonStyle(.borderedProminent)" : "buttonStyle(.bordered)"
        let liveStyle = state.macWorkspaceMode == "Live Diff" ? "buttonStyle(.borderedProminent)" : "buttonStyle(.bordered)"

        let paramRowsXML = profile.orderedParameters.map { pair in
            let mutability: String
            switch pair.key {
            case "orientation", "h-size", "v-size", "color-scheme", "contrast", "reduced-motion", "reduced-transparency", "dynamic-type", "bold-text", "spatial":
                mutability = "Runtime Live"
            default:
                mutability = "Session / Locale"
            }
            let badgeColor = mutability == "Runtime Live" ? "green" : "secondary"
            return """
                    <TableRow id="\(xmlEscape(pair.key))">
                      <Text style="font(.callout).monospaced()">\(xmlEscape(pair.key))</Text>
                      <Text style="font(.callout).bold()">\(xmlEscape(pair.value))</Text>
                      <Text style="font(.caption).foregroundStyle(.\(badgeColor))">\(mutability)</Text>
                    </TableRow>
            """
        }.joined(separator: "\n")

        return """
        <HSplitView id="dn-mac-hsplit">
          <ScrollView id="dn-mac-sidebar" style="frame(minWidth: 230, idealWidth: 260, maxWidth: 320)">
            <VStack alignment="leading" spacing="14" style="padding(16).frame(maxWidth: .infinity, alignment: .leading)">
              <VStack alignment="leading" spacing="4">
                <Label systemImage="laptopcomputer" style="font(.headline).foregroundStyle(.blue)">
                  <Text>macOS Split Studio</Text>
                </Label>
                <Text style="font(.caption).foregroundStyle(.secondary)">Native HSplitView, VSplitView, PasteButton &amp; Cmd shortcuts.</Text>
              </VStack>

              <Divider />

              <VStack alignment="leading" spacing="8">
                <Text style="font(.caption2).bold().foregroundStyle(.secondary)">KEYBOARD SHORTCUTS</Text>
                <Button id="btn-dn-mac-mode-studio" style='\(studioStyle).keyboardShortcut("1", modifiers: .command)'>
                  <Label systemImage="rectangle.split.2x1" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text>Studio (⌘1)</Text>
                  </Label>
                </Button>
                <Button id="btn-dn-mac-mode-inspector" style='\(inspectorStyle).keyboardShortcut("2", modifiers: .command)'>
                  <Label systemImage="sidebar.right" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text>Inspector (⌘2)</Text>
                  </Label>
                </Button>
                <Button id="btn-dn-mac-mode-live" style='\(liveStyle).keyboardShortcut("3", modifiers: .command)'>
                  <Label systemImage="waveform.path.ecg" style="frame(maxWidth: .infinity, alignment: .leading)">
                    <Text>Live Diff (⌘3)</Text>
                  </Label>
                </Button>
              </VStack>

              <Divider />

              <VStack alignment="leading" spacing="8">
                <Text style="font(.caption2).bold().foregroundStyle(.secondary)">MACOS PASTEBOARD</Text>
                <PasteButton id="dn-mac-paste" />
                <Text id="dn-mac-paste-status" style="font(.caption).foregroundStyle(.secondary).lineLimit(3)">\(xmlEscape(state.macPastedPreview))</Text>
              </VStack>
            </VStack>
          </ScrollView>

          <VSplitView id="dn-mac-vsplit">
            <ScrollView id="dn-mac-top-pane" style="frame(minHeight: 220, idealHeight: 280)">
              <VStack alignment="leading" spacing="14" style="padding(18).frame(maxWidth: .infinity, alignment: .leading)">
                <HStack>
                  <VStack alignment="leading" spacing="3">
                    <Text style="font(.title3).bold()">macOS Negotiated Workspace</Text>
                    <Text id="dn-mac-status" style="font(.caption).foregroundStyle(.secondary)">Mode: \(xmlEscape(state.macWorkspaceMode)) · Shortcut activations: \(state.macShortcutHits) · Scheme: \(xmlEscape(profile.colorScheme.rawValue))</Text>
                  </VStack>
                  <Spacer />
                  <Text style="font(.caption).bold().foregroundStyle(.blue).padding(.horizontal, 10).padding(.vertical, 5).background(.blue.opacity(0.14), in: .capsule)">target=macos</Text>
                </HStack>

                \(acceptTelemetryCardVML(acceptHeader: escapedHeader, profile: profile, compact: false))
              </VStack>
            </ScrollView>

            <VStack alignment="leading" spacing="8" style="padding(14).frame(minHeight: 220, maxHeight: .infinity)">
              <HStack>
                <Label systemImage="tablecells.fill" style="font(.headline)">
                  <Text>Parsed RFC 9110 Accept Parameters</Text>
                </Label>
                <Spacer />
                <Text id="dn-mac-table-selection" style="font(.caption).monospaced().foregroundStyle(.secondary)">Selected: \(xmlEscape(selectedParam))</Text>
              </HStack>
              <Table id="dn-mac-accept-table" selection="\(xmlEscape(selectedParam))" style="frame(maxWidth: .infinity, maxHeight: .infinity)">
                <TableColumn title="Parameter" />
                <TableColumn title="Live Value" />
                <TableColumn title="Lifecycle" />
        \(paramRowsXML)
              </Table>
            </VStack>
          </VSplitView>
        </HSplitView>
        """
    }

    // MARK: - iOS & iPadOS (Adaptive Compact vs Regular Layout, EditButton, MultiDatePicker, ColorPicker)

    private static func iOSDeviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState
    ) -> String {
        let profile = parsed.profile
        let isRegularWide = profile.target == .ipados || profile.horizontalSizeClass == .regular
        let escapedHeader = xmlEscape(acceptHeader)
        let joinedDates = state.iosSelectedDates.joined(separator: ",")
        let dateReadout = state.iosSelectedDates.isEmpty ? "None selected" : state.iosSelectedDates.joined(separator: ", ")

        let listRowsXML = state.iosItems.enumerated().map { idx, item in
            """
                <HStack id="dn-ios-row-\(idx)" spacing="10">
                  <Image systemName="checkmark.circle.fill" style="foregroundStyle(.blue)" />
                  <Text>\(xmlEscape(item))</Text>
                </HStack>
            """
        }.joined(separator: "\n")

        let editableListCard = """
            <VStack alignment="leading" spacing="10" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
              <HStack>
                <Label systemImage="list.bullet.rectangle.portrait.fill" style="font(.headline).foregroundStyle(.blue)">
                  <Text>Native EditButton &amp; List</Text>
                </Label>
                <Spacer />
                <EditButton id="dn-ios-edit-btn" />
              </HStack>
              <Text style="font(.caption).foregroundStyle(.secondary)">iOS/iPadOS-only &lt;EditButton&gt; toggles SwiftUI EditMode directly inside VML.</Text>
              <List id="dn-ios-editable-list" style="listStyle(.insetGrouped).frame(height: 220).clipShape(.rect(cornerRadius: 12))">
                <Section>
                  <Text template="header" style="font(.caption).foregroundStyle(.secondary)">Capabilities</Text>
        \(listRowsXML)
                </Section>
              </List>
              <ColorPicker id="dn-ios-colorpicker" selection="\(xmlEscape(state.iosAccentHex))" supportsOpacity="false">
                <Text style="font(.subheadline).bold()">Live Theme Tint (\(xmlEscape(state.iosAccentHex)))</Text>
              </ColorPicker>
            </VStack>
        """

        let multiDateCard = """
            <VStack alignment="leading" spacing="10" style="padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
              <HStack>
                <Label systemImage="calendar.badge.checkmark" style="font(.headline).foregroundStyle(.indigo)">
                  <Text>Native MultiDatePicker</Text>
                </Label>
                <Spacer />
                <Text id="dn-ios-dates-readout" style="font(.caption2).monospaced().foregroundStyle(.secondary)">\(xmlEscape(dateReadout))</Text>
              </HStack>
              <MultiDatePicker id="dn-ios-multidate" values="\(xmlEscape(joinedDates))">
                <Text>Schedule Dates</Text>
              </MultiDatePicker>
            </VStack>
        """

        let adaptiveStage: String
        if isRegularWide {
            adaptiveStage = """
            <HStack alignment="top" spacing="16">
            \(editableListCard)
            \(multiDateCard)
            </HStack>
            """
        } else {
            adaptiveStage = """
            <VStack alignment="leading" spacing="16">
            \(editableListCard)
            \(multiDateCard)
            </VStack>
            """
        }

        let badgeLabel = "\(profile.target.displayName) · \(profile.horizontalSizeClass.rawValue) · \(profile.orientation.rawValue)"

        return """
        <ScrollView id="dn-ios-scroll">
          <VStack alignment="leading" spacing="16" style="padding(16).frame(maxWidth: \(isRegularWide ? "960" : "640")).frame(maxWidth: .infinity)">
            <VStack alignment="leading" spacing="6">
              <HStack>
                <Text style="font(.title2).bold()">\(profile.target == .ipados ? "iPadOS Adaptive Canvas" : "iOS Native Canvas")</Text>
                <Spacer />
                <Text id="dn-ios-layout-badge" style="font(.caption2).bold().foregroundStyle(.indigo).padding(.horizontal, 10).padding(.vertical, 5).background(.indigo.opacity(0.14), in: .capsule)">\(xmlEscape(badgeLabel))</Text>
              </HStack>
              <Text style="font(.subheadline).foregroundStyle(.secondary)">Rotate device, resize Split View, or toggle Dark Mode — the client updates Accept: text/swiftui+vml at runtime and renegotiates the layout.</Text>
            </VStack>

            \(adaptiveStage)

            \(acceptTelemetryCardVML(acceptHeader: escapedHeader, profile: profile, compact: !isRegularWide))
          </VStack>
        </ScrollView>
        """
    }

    // MARK: - watchOS (VerticalPage TabView, Digital Crown Rotation, Accessory Gauge, TextFieldLink)

    private static func watchOSDeviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState
    ) -> String {
        let profile = parsed.profile
        let clamped = min(max(state.watchCrownValue, 0), 100)
        let intCrown = Int(clamped.rounded())

        return """
        <TabView id="dn-watch-tabs" style="tabViewStyle(.verticalPage)">
          <VStack id="dn-watch-crown-host" crownValue="\(intCrown)" alignment="center" spacing="8" style="padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).focusable(true).digitalCrownRotation($crownValue)">
            <Text style="font(.caption2).bold().foregroundStyle(.mint)">DIGITAL CROWN</Text>
            <Gauge id="dn-watch-gauge" value="\(intCrown)" lowerBound="0" upperBound="100" style="gaugeStyle(.accessoryCircular).tint(.mint)">
              <Text template="label">Dial</Text>
              <Text id="dn-watch-crown-readout" template="currentValueLabel">\(intCrown)</Text>
              <Text template="minimumValueLabel">0</Text>
              <Text template="maximumValueLabel">100</Text>
            </Gauge>
            <HStack spacing="8">
              <Button id="btn-dn-watch-crown-minus" style="buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini)">
                <Text>-10</Text>
              </Button>
              <Button id="btn-dn-watch-crown-plus" style="buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.mini)">
                <Text>+10</Text>
              </Button>
            </HStack>
          </VStack>

          <VStack alignment="leading" spacing="8" style="padding(10).frame(maxWidth: .infinity, maxHeight: .infinity)">
            <Label systemImage="waveform.and.mic" style="font(.caption).bold().foregroundStyle(.cyan)">
              <Text>watchOS Input</Text>
            </Label>
            <TextFieldLink id="dn-watch-textlink" prompt="Quick Note">
              <Label systemImage="pencil.and.outline">
                <Text>Dictate / Scribble</Text>
              </Label>
            </TextFieldLink>
            <Text id="dn-watch-note-status" style="font(.caption2).foregroundStyle(.secondary).lineLimit(3)">\(xmlEscape(state.watchQuickNote))</Text>
          </VStack>

          <ScrollView id="dn-watch-accept-scroll">
            <VStack alignment="leading" spacing="6" style="padding(8).frame(maxWidth: .infinity, alignment: .leading)">
              <Text style="font(.caption2).bold().foregroundStyle(.orange)">ACCEPT HEADER</Text>
              <Text style="font(.caption2).monospaced()">target=\(xmlEscape(profile.target.rawValue))</Text>
              <Text style="font(.caption2).monospaced()">input=\(xmlEscape(profile.input.rawValue))</Text>
              <Text style="font(.caption2).monospaced()">scheme=\(xmlEscape(profile.colorScheme.rawValue))</Text>
              <Text style="font(.caption2).monospaced()">type=\(xmlEscape(profile.dynamicType))</Text>
              <Text style="font(.caption2).monospaced()">locale=\(xmlEscape(profile.locale))</Text>
              <Text style="font(.caption2).monospaced()">tz=\(xmlEscape(profile.timeZone))</Text>
            </VStack>
          </ScrollView>
        </TabView>
        """
    }

    // MARK: - tvOS (focusSection(), buttonStyle(.card) Hero Shelf, 10-Foot Living-Room UI)

    private static func tvOSDeviceNativeVML(
        acceptHeader: String,
        parsed: FyreAcceptHeader,
        state: DeviceNativeShowcaseState
    ) -> String {
        let profile = parsed.profile
        let escapedHeader = xmlEscape(acceptHeader)

        let cards: [(id: String, title: String, subtitle: String, symbol: String, color: String, detail: String)] = [
            ("spatial", "Spatial &amp; 3D", "visionOS RealityView", "visionpro", "cyan", "On Apple Vision Pro, this exact route negotiates target=visionos and streams declarative 3D primitives inside RealityView plus floating ornaments."),
            ("negotiation", "RFC 9110 Accept", "text/swiftui+vml", "antenna.radiowaves.left.and.right", "mint", "Every request carries target, os, input, orientation, size classes, color-scheme, gamut, Dynamic Type, locale, dir, and IANA timezone."),
            ("pipeline", "Zero-DOM Diffs", "RenderOp Commits", "bolt.fill", "orange", "Server responses update live nodes atomically over FyreBridge without re-parsing the full VML tree or losing Siri Remote focus."),
            ("focus", "Siri Remote Focus", "focusSection() + .card", "appletvremote.gen4.fill", "purple", "This tvOS layout uses native focusSection() regions and buttonStyle(.card) tiles so directional navigation feels 100% Apple TV native."),
        ]

        let activeCard = cards.first(where: { $0.id == state.tvSelectedCardID }) ?? cards[0]

        let shelfCardsXML = cards.map { card in
            let isSelected = card.id == activeCard.id
            let badgeText = isSelected ? "Active" : "Select"
            return """
                  <Button id="btn-dn-tv-card-\(card.id)" style="buttonStyle(.card)">
                    <VStack alignment="leading" spacing="14" style="padding(28).frame(width: 340, height: 210, alignment: .topLeading)">
                      <HStack>
                        <Image systemName="\(card.symbol)" style="font(.title2).foregroundStyle(.\(card.color))" />
                        <Spacer />
                        <Text style="font(.caption2).bold().foregroundStyle(.\(card.color))">\(badgeText)</Text>
                      </HStack>
                      <Spacer />
                      <Text style="font(.headline).bold()">\(card.title)</Text>
                      <Text style="font(.caption).foregroundStyle(.secondary)">\(card.subtitle)</Text>
                    </VStack>
                  </Button>
            """
        }.joined(separator: "\n")

        return """
        <ScrollView id="dn-tv-scroll">
          <VStack alignment="leading" spacing="36" style="padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: .infinity, alignment: .leading)">
            <VStack alignment="leading" spacing="14" style="padding(36).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: .rect(cornerRadius: 28, style: .continuous)).focusSection()">
              <HStack spacing="16">
                <Image systemName="\(activeCard.symbol)" style="font(.title).foregroundStyle(.\(activeCard.color))" />
                <VStack alignment="leading" spacing="4">
                  <Text id="dn-tv-hero-title" style="font(.title2).bold()">\(activeCard.title)</Text>
                  <Text style="font(.caption).foregroundStyle(.secondary)">Negotiated for Apple TV · target=tvos · input=\(xmlEscape(profile.input.rawValue)) · gamut=\(xmlEscape(profile.displayGamut.rawValue))</Text>
                </VStack>
                <Spacer />
                <Text style="font(.caption).bold().foregroundStyle(.\(activeCard.color)).padding(.horizontal, 16).padding(.vertical, 8).background(.\(activeCard.color).opacity(0.18), in: .capsule)">target=tvos</Text>
              </HStack>
              <Text id="dn-tv-hero-detail" style="font(.callout).foregroundStyle(.secondary)">\(activeCard.detail)</Text>
            </VStack>

            <VStack alignment="leading" spacing="18" style="focusSection()">
              <Text style="font(.headline)">Siri Remote Card Shelf</Text>
              <ScrollView axes="horizontal" showsIndicators="false">
                <HStack spacing="32" style="padding(.vertical, 16).padding(.horizontal, 8)">
        \(shelfCardsXML)
                </HStack>
              </ScrollView>
            </VStack>

            \(acceptTelemetryCardVML(acceptHeader: escapedHeader, profile: profile, compact: false))
          </VStack>
        </ScrollView>
        """
    }

    // MARK: - Shared RFC 9110 Accept Header Telemetry Card

    private static func acceptTelemetryCardVML(
        acceptHeader: String,
        profile: FyreClientProfile,
        compact: Bool
    ) -> String {
        let pad = compact ? "12" : "16"
        return """
        <VStack id="dn-accept-card" alignment="leading" spacing="10" style="padding(\(pad)).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 16))">
          <HStack>
            <Label systemImage="network" style="font(.headline).foregroundStyle(.mint)">
              <Text>Live RFC 9110 Accept Header</Text>
            </Label>
            <Spacer />
            <Text style="font(.caption2).monospaced().foregroundStyle(.secondary)">\(xmlEscape(profile.colorScheme.rawValue)) · \(xmlEscape(profile.locale))</Text>
          </HStack>
          <Text id="dn-accept-raw" style="font(.caption2).monospaced().foregroundStyle(.secondary).lineSpacing(3)">Accept: \(acceptHeader)</Text>
          <Divider />
          <Grid alignment="leading" horizontalSpacing="14" verticalSpacing="6">
            <GridRow>
              <Text style="font(.caption2).bold().foregroundStyle(.secondary)">Platform</Text>
              <Text style="font(.caption).monospaced()">\(xmlEscape(profile.target.rawValue)) \(xmlEscape(profile.osVersion)) (\(xmlEscape(profile.input.rawValue)))</Text>
            </GridRow>
            <GridRow>
              <Text style="font(.caption2).bold().foregroundStyle(.secondary)">Viewport</Text>
              <Text style="font(.caption).monospaced()">\(xmlEscape(profile.orientation.rawValue)) · h=\(xmlEscape(profile.horizontalSizeClass.rawValue)) v=\(xmlEscape(profile.verticalSizeClass.rawValue)) · @\(xmlEscape(String(format: "%.0fx", profile.displayScale))) \(xmlEscape(profile.displayGamut.rawValue))</Text>
            </GridRow>
            <GridRow>
              <Text style="font(.caption2).bold().foregroundStyle(.secondary)">Appearance</Text>
              <Text style="font(.caption).monospaced()">\(xmlEscape(profile.colorScheme.rawValue)) · \(xmlEscape(profile.contrast.rawValue)) · type=\(xmlEscape(profile.dynamicType)) · motion=\(profile.reducedMotion ? "reduced" : "full")</Text>
            </GridRow>
            <GridRow>
              <Text style="font(.caption2).bold().foregroundStyle(.secondary)">Locale &amp; TZ</Text>
              <Text style="font(.caption).monospaced()">\(xmlEscape(profile.locale)) (\(xmlEscape(profile.layoutDirection.rawValue))) · \(xmlEscape(profile.timeZone)) · \(xmlEscape(profile.hourCycle.rawValue)) · \(xmlEscape(profile.measurementSystem.rawValue))</Text>
            </GridRow>
          </Grid>
        </VStack>
        """
    }

    private static func xmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

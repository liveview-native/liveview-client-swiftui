import Foundation
import SwiftUI
import FyreBridge
#if os(macOS)
import AppKit
#elseif canImport(UIKit) && !os(watchOS)
import UIKit
#endif

// MARK: - Environment Keys

extension EnvironmentValues {
    @Entry var fyreAccessibilityFocus: AccessibilityFocusState<FyreNodeID?>.Binding? = nil
}

// MARK: - ARIA Live Politeness & Spec

/// Politeness level for WAI-ARIA live regions (`aria-live` and implicit `role="alert"` / `"status"`).
public enum FyreAriaLivePoliteness: String, Sendable, Equatable, Hashable {
    case off
    case polite
    case assertive
}

/// Child accessibility grouping strategy derived from WAI-ARIA `role`.
public enum FyreAccessibilityChildBehavior: Sendable, Equatable {
    case inherit
    case contain
    case combine
}

/// Parsed, equatable snapshot of DOM/ARIA accessibility attributes on a ``FyreNode``.
///
/// Computed only when attributes change on `FyreNode` so views without ARIA mutations
/// pay zero extra SwiftUI observation invalidations.
public struct FyreAccessibilitySpec: Sendable, Equatable {
    public static let empty = FyreAccessibilitySpec()

    public let role: String?
    public let label: String?
    public let hint: String?
    public let hidden: Bool?
    public let headingLevel: Int?
    public let checked: String?
    public let selected: Bool?
    public let expanded: Bool?
    public let disabled: Bool?
    public let valueNow: String?
    public let valueMin: String?
    public let valueMax: String?
    public let valueText: String?
    public let livePoliteness: FyreAriaLivePoliteness

    public init(
        role: String? = nil,
        label: String? = nil,
        hint: String? = nil,
        hidden: Bool? = nil,
        headingLevel: Int? = nil,
        checked: String? = nil,
        selected: Bool? = nil,
        expanded: Bool? = nil,
        disabled: Bool? = nil,
        valueNow: String? = nil,
        valueMin: String? = nil,
        valueMax: String? = nil,
        valueText: String? = nil,
        livePoliteness: FyreAriaLivePoliteness = .off
    ) {
        self.role = role
        self.label = label
        self.hint = hint
        self.hidden = hidden
        self.headingLevel = headingLevel
        self.checked = checked
        self.selected = selected
        self.expanded = expanded
        self.disabled = disabled
        self.valueNow = valueNow
        self.valueMin = valueMin
        self.valueMax = valueMax
        self.valueText = valueText
        self.livePoliteness = livePoliteness
    }

    /// Parses WAI-ARIA and semantic accessibility attributes from a node's attribute map.
    public static func parse(from attributes: [String: String]) -> FyreAccessibilitySpec {
        guard !attributes.isEmpty else { return .empty }

        let role = normalizedNonEmpty(attributes["role"])?.lowercased()
        let label = normalizedNonEmpty(attributes["aria-label"])
        let hint = normalizedNonEmpty(attributes["aria-hint"])
            ?? normalizedNonEmpty(attributes["aria-description"])
        let hidden = parseAriaBool(attributes["aria-hidden"])
        let checked = normalizedNonEmpty(attributes["aria-checked"])?.lowercased()
        let selected = parseAriaBool(attributes["aria-selected"])
        let expanded = parseAriaBool(attributes["aria-expanded"])
        let disabled = parseAriaBool(attributes["aria-disabled"])
        let valueNow = normalizedNonEmpty(attributes["aria-valuenow"])
        let valueMin = normalizedNonEmpty(attributes["aria-valuemin"])
        let valueMax = normalizedNonEmpty(attributes["aria-valuemax"])
        let valueText = normalizedNonEmpty(attributes["aria-valuetext"])

        let headingLevel: Int? = {
            guard let raw = normalizedNonEmpty(attributes["aria-level"]),
                  let parsed = Int(raw),
                  (1...6).contains(parsed)
            else {
                return nil
            }
            return parsed
        }()

        let livePoliteness: FyreAriaLivePoliteness = {
            if let rawLive = normalizedNonEmpty(attributes["aria-live"])?.lowercased() {
                switch rawLive {
                case "assertive": return .assertive
                case "polite": return .polite
                case "off": return .off
                default: break
                }
            }
            switch role {
            case "alert":
                return .assertive
            case "status", "log":
                return .polite
            default:
                return .off
            }
        }()

        if role == nil,
           label == nil,
           hint == nil,
           hidden == nil,
           headingLevel == nil,
           checked == nil,
           selected == nil,
           expanded == nil,
           disabled == nil,
           valueNow == nil,
           valueMin == nil,
           valueMax == nil,
           valueText == nil,
           livePoliteness == .off
        {
            return .empty
        }

        return FyreAccessibilitySpec(
            role: role,
            label: label,
            hint: hint,
            hidden: hidden,
            headingLevel: headingLevel,
            checked: checked,
            selected: selected,
            expanded: expanded,
            disabled: disabled,
            valueNow: valueNow,
            valueMin: valueMin,
            valueMax: valueMax,
            valueText: valueText,
            livePoliteness: livePoliteness
        )
    }

    /// Whether any ARIA or semantic accessibility attribute is specified.
    public var hasExplicitSemantics: Bool {
        self != .empty
    }

    /// SwiftUI accessibility traits derived from `role` and `aria-selected`.
    public var resolvedTraits: AccessibilityTraits {
        var traits: AccessibilityTraits = []
        switch role {
        case "button", "menuitem", "tab":
            traits.formUnion(.isButton)
        case "link":
            traits.formUnion(.isLink)
        case "heading":
            traits.formUnion(.isHeader)
        case "img", "image":
            traits.formUnion(.isImage)
        case "searchbox":
            traits.formUnion(.isSearchField)
        case "tablist":
            traits.formUnion(.isTabBar)
        case "summary":
            traits.formUnion(.isSummaryElement)
        case "text", "status", "note", "alert", "log":
            traits.formUnion(.isStaticText)
        case "dialog", "alertdialog", "modal":
            traits.formUnion(.isModal)
        case "switch", "checkbox", "radio", "toggle":
            traits.formUnion(.isToggle)
        case "progressbar", "timer", "marquee":
            traits.formUnion(.updatesFrequently)
        default:
            break
        }

        if selected == true {
            traits.formUnion(.isSelected)
        }
        return traits
    }

    /// SwiftUI heading level derived from `role="heading"` and `aria-level="1"..."6"`.
    public var resolvedHeadingLevel: AccessibilityHeadingLevel? {
        guard role == "heading" || headingLevel != nil else { return nil }
        switch headingLevel {
        case 1: return .h1
        case 2: return .h2
        case 3: return .h3
        case 4: return .h4
        case 5: return .h5
        case 6: return .h6
        default: return role == "heading" ? .unspecified : nil
        }
    }

    /// Container child grouping strategy derived from `role`.
    public var childBehavior: FyreAccessibilityChildBehavior {
        switch role {
        case "group", "region", "form", "navigation", "main", "banner",
             "contentinfo", "complementary", "list", "listitem", "toolbar",
             "tablist", "dialog", "alertdialog", "menu":
            return .contain
        case "button", "link", "tab", "checkbox", "switch", "radio", "menuitem", "img", "image":
            return label != nil ? .combine : .inherit
        default:
            return .inherit
        }
    }

    /// Human-readable accessibility value synthesized from `aria-valuetext`, `aria-valuenow/min/max`,
    /// `aria-checked`, `aria-expanded`, and `aria-disabled`.
    public var resolvedValue: String? {
        var components: [String] = []

        if let valueText {
            components.append(valueText)
        } else if let valueNow {
            if let now = Double(valueNow), now.isFinite,
               let minRaw = valueMin, let minVal = Double(minRaw), minVal.isFinite,
               let maxRaw = valueMax, let maxVal = Double(maxRaw), maxVal.isFinite,
               maxVal > minVal
            {
                if minVal == 0 && maxVal == 100 {
                    let pct = Int(((now - minVal) / (maxVal - minVal) * 100.0).rounded())
                    components.append("\(pct)%")
                } else {
                    components.append("\(valueNow) of \(maxRaw)")
                }
            } else {
                components.append(valueNow)
            }
        }

        if let checked {
            switch checked {
            case "true": components.append("Checked")
            case "false": components.append("Unchecked")
            case "mixed": components.append("Mixed")
            default: break
            }
        }

        if let expanded {
            components.append(expanded ? "Expanded" : "Collapsed")
        }

        if disabled == true {
            components.append("Disabled")
        }

        guard !components.isEmpty else { return nil }
        return components.joined(separator: ", ")
    }

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseAriaBool(_ raw: String?) -> Bool? {
        guard let value = normalizedNonEmpty(raw)?.lowercased() else { return nil }
        switch value {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }
}

// MARK: - Live Region Announcement Dispatcher

/// Dispatches WAI-ARIA `aria-live` polite and assertive announcements through
/// `AccessibilityNotification.Announcement`.
@MainActor
public enum FyreAccessibilityAnnouncementDispatcher {
    /// Overridable sink used by automated tests to observe announcements deterministically.
    public static var onAnnounce: (@MainActor (_ text: String, _ politeness: FyreAriaLivePoliteness) -> Void)?

    /// Posts an accessibility announcement when `text` is non-empty and `politeness != .off`.
    public static func announce(_ text: String, politeness: FyreAriaLivePoliteness) {
        guard politeness != .off else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        onAnnounce?(trimmed, politeness)

        var attributed = AttributedString(trimmed)
        if politeness == .assertive {
            attributed.accessibilitySpeechAnnouncementPriority = .high
        }
        AccessibilityNotification.Announcement(attributed).post()
    }
}

// MARK: - Dynamic Type Scale & Display Refresh Rate Helpers

/// Maps SwiftUI `DynamicTypeSize` settings to continuous CSS `env(preferred-text-scale)` ratios
/// relative to Apple's default `.large` (17 pt body) baseline.
public enum FyreDynamicTypeScale {
    public static func scaleFactor(for dynamicTypeSize: DynamicTypeSize) -> Double {
        switch dynamicTypeSize {
        case .xSmall: return 14.0 / 17.0
        case .small: return 15.0 / 17.0
        case .medium: return 16.0 / 17.0
        case .large: return 1.0
        case .xLarge: return 19.0 / 17.0
        case .xxLarge: return 21.0 / 17.0
        case .xxxLarge: return 23.0 / 17.0
        case .accessibility1: return 28.0 / 17.0
        case .accessibility2: return 33.0 / 17.0
        case .accessibility3: return 40.0 / 17.0
        case .accessibility4: return 47.0 / 17.0
        case .accessibility5: return 53.0 / 17.0
        @unknown default: return 1.0
        }
    }
}

/// Reports the active screen's native refresh rate (including ProMotion 120Hz displays).
@MainActor
public enum FyreDisplayMetrics {
    public static func currentRefreshRateHz() -> Double {
        #if os(macOS)
        let fps = NSScreen.main?.maximumFramesPerSecond
            ?? NSScreen.screens.map(\.maximumFramesPerSecond).max()
            ?? 60
        return fps > 0 ? Double(fps) : 60.0
        #elseif os(iOS) || os(tvOS)
        let activeScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        if let fps = activeScene?.screen.maximumFramesPerSecond, fps > 0 {
            return Double(fps)
        }
        return 60.0
        #elseif os(visionOS)
        return 90.0
        #else
        return 60.0
        #endif
    }
}

// MARK: - SwiftUI ARIA & VoiceOver Focus Bridge Modifier

/// Bridges ``FyreNode/accessibilitySpec``, `aria-live` updates, and `@AccessibilityFocusState`
/// onto rendered `NodeView` elements without flipping SwiftUI structural identity.
@MainActor
struct FyreAccessibilityBridgeModifier: ViewModifier {
    let node: FyreNode
    let isFrozenSnapshot: Bool
    let isStructuralContainer: Bool

    @Environment(\.fyreAccessibilityFocus) private var accessibilityFocus

    @State private var lastAnnouncedLiveText: String?

    func body(content: Content) -> some View {
        let spec = node.accessibilitySpec
        let base = applySemantics(to: content, spec: spec)
        let focused = applyVoiceOverFocus(to: base)
        applyLiveRegion(to: focused, spec: spec)
    }

    @ViewBuilder
    private func applySemantics(to content: Content, spec: FyreAccessibilitySpec) -> some View {
        if !spec.hasExplicitSemantics {
            content
        } else {
            let grouped = applyChildBehavior(to: content, behavior: spec.childBehavior)
            let labeled = applyLabel(to: grouped, label: spec.label)
            let hinted = applyHint(to: labeled, hint: spec.hint)
            let valued = applyValue(to: hinted, value: spec.resolvedValue)
            let headed = applyHeading(to: valued, level: spec.resolvedHeadingLevel)
            let traited = applyTraits(to: headed, traits: spec.resolvedTraits)
            applyHidden(to: traited, hidden: spec.hidden)
        }
    }

    @ViewBuilder
    private func applyChildBehavior<V: View>(to view: V, behavior: FyreAccessibilityChildBehavior) -> some View {
        switch behavior {
        case .inherit:
            view
        case .contain:
            view.accessibilityElement(children: .contain)
        case .combine:
            view.accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func applyLabel<V: View>(to view: V, label: String?) -> some View {
        if let label {
            view.accessibilityLabel(SwiftUI.Text(verbatim: label))
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyHint<V: View>(to view: V, hint: String?) -> some View {
        if let hint {
            view.accessibilityHint(SwiftUI.Text(verbatim: hint))
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyValue<V: View>(to view: V, value: String?) -> some View {
        if let value {
            view.accessibilityValue(SwiftUI.Text(verbatim: value))
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyHeading<V: View>(to view: V, level: AccessibilityHeadingLevel?) -> some View {
        if let level {
            view.accessibilityHeading(level)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyTraits<V: View>(to view: V, traits: AccessibilityTraits) -> some View {
        if traits != [] {
            view.accessibilityAddTraits(traits)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyHidden<V: View>(to view: V, hidden: Bool?) -> some View {
        if let hidden {
            view.accessibilityHidden(hidden)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyVoiceOverFocus<V: View>(to view: V) -> some View {
        if !isFrozenSnapshot, !isStructuralContainer, let binding = accessibilityFocus {
            // Attach `.accessibilityFocused` via a zero-hit-test overlay anchor so
            // offscreen `ImageRenderer` snapshots still render `view` without skipping
            // its subtree, while live VoiceOver scenes focus the exact node frame from frame 1.
            view.overlay {
                SwiftUI.Color.clear
                    .allowsHitTesting(false)
                    .accessibilityFocused(binding, equals: node.id)
            }
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyLiveRegion<V: View>(to view: V, spec: FyreAccessibilitySpec) -> some View {
        if !isFrozenSnapshot, spec.livePoliteness != .off {
            let liveText = node.liveRegionAnnouncementText
            view
                .onAppear {
                    if !liveText.isEmpty, lastAnnouncedLiveText != liveText {
                        lastAnnouncedLiveText = liveText
                        FyreAccessibilityAnnouncementDispatcher.announce(
                            liveText,
                            politeness: spec.livePoliteness
                        )
                    }
                }
                .onChange(of: liveText) { _, newValue in
                    guard !newValue.isEmpty, newValue != lastAnnouncedLiveText else { return }
                    lastAnnouncedLiveText = newValue
                    FyreAccessibilityAnnouncementDispatcher.announce(
                        newValue,
                        politeness: spec.livePoliteness
                    )
                }
        } else {
            view
        }
    }
}

import Foundation
import CoreGraphics
import SwiftUI
import FyreBridge

extension FyreElementRegistry {
    func registerBuiltInControlTextImageViews() {
        registerView("Button") { Button(node: $0) }
        #if os(iOS)
        registerView("EditButton") { EditButton(node: $0) }
        #endif
        registerView("PasteButton") { PasteButton(node: $0) }
        registerView("ContentUnavailableView") { ContentUnavailableView(node: $0) }
        registerView("Gauge") { Gauge(node: $0) }
        registerView("ProgressView") { ProgressView(node: $0) }
        registerView("Link") { Link(node: $0) }
        registerView("ShareLink") { ShareLink(node: $0) }
        registerView("SharePreview") { _ in EmptyView() }
        registerView("TextFieldLink") { TextFieldLink(node: $0) }
        registerView("Menu") { Menu(node: $0) }
        registerView("ColorPicker") { ColorPicker(node: $0) }
        registerView("DatePicker") { DatePicker(node: $0) }
        registerView("MultiDatePicker") { MultiDatePicker(node: $0) }
        registerView("Picker") { Picker(node: $0) }
        registerView("Slider") { Slider(node: $0) }
        registerView("Stepper") { Stepper(node: $0) }
        registerView("Toggle") { Toggle(node: $0) }
        registerView("Label") { Label(node: $0) }
        registerView("SecureField") { SecureField(node: $0) }
        registerView("TextEditor") { TextEditor(node: $0) }
        registerView("TextField") { TextField(node: $0) }
        registerView("Text", contextSpecificModifiers: true) { TextView(node: $0) }
        registerView("FontFace") { FontFaceView(node: $0) }
        registerView("Image", contextSpecificModifiers: true) { ImageView(node: $0) }
        registerView("AsyncImage", contextSpecificModifiers: true) { AsyncImage(node: $0) }
    }
}

// MARK: - Shared Control Helpers

struct FyreControlParseError: Error {}

enum FyreControlHelpers {
    @MainActor
    static let jsonDecoder = JSONDecoder()

    @MainActor
    static func isDisabled(_ node: FyreNode) -> Bool {
        node.isDisabled
    }

    @MainActor
    static func activate(
        _ node: FyreNode,
        session: FyreTabSession?,
        fyreContext: FyreRenderContext,
        isFrozenSnapshot: Bool
    ) {
        guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
        if let activeSession = session ?? fyreContext.session {
            activeSession.activate(node.id)
        } else {
            fyreContext.withNode(node).activate(node.id)
        }
    }

    @MainActor
    static func editControl(
        _ node: FyreNode,
        state: FyreControlState,
        session: FyreTabSession?,
        fyreContext: FyreRenderContext,
        isFrozenSnapshot: Bool
    ) {
        guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
        if let activeSession = session ?? fyreContext.session {
            activeSession.editControl(node.id, state: state)
        } else {
            fyreContext.withNode(node).editControl(node.id, state: state)
        }
    }

    @MainActor
    static func dispatchCustomEvent(
        _ node: FyreNode,
        name: String,
        detail: [String: Any],
        session: FyreTabSession?,
        fyreContext: FyreRenderContext,
        isFrozenSnapshot: Bool
    ) {
        guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
        if let activeSession = session ?? fyreContext.session {
            activeSession.dispatchCustomEvent(node.id, name: name, detail: detail)
        } else {
            fyreContext.withNode(node).dispatchCustomEvent(node.id, name: name, detail: detail)
        }
    }

    @MainActor
    static func updateBinding(
        _ node: FyreNode,
        attributeName: String,
        value: String?,
        eventName: String,
        session: FyreTabSession?,
        fyreContext: FyreRenderContext,
        isFrozenSnapshot: Bool
    ) {
        guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
        if let activeSession = session ?? fyreContext.session {
            activeSession.updateBinding(
                node.id,
                attributeName: attributeName,
                value: value,
                eventName: eventName
            )
        } else {
            fyreContext.withNode(node).updateBinding(
                node.id,
                attributeName: attributeName,
                value: value,
                eventName: eventName
            )
        }
    }

    @MainActor
    static func navigate(
        _ node: FyreNode,
        to url: URL,
        session: FyreTabSession?,
        fyreContext: FyreRenderContext,
        isFrozenSnapshot: Bool
    ) {
        guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
        if let activeSession = session ?? fyreContext.session {
            activeSession.navigate(to: url)
        } else {
            fyreContext.withNode(node).navigate(to: url)
        }
    }

    @MainActor
    static func activeURL(for session: FyreTabSession?) -> URL? {
        guard let navigation = session?.navigation else { return nil }
        return navigation.activeFullScreenCover?.url
            ?? navigation.activeSheet?.url
            ?? navigation.path.last?.url
            ?? navigation.rootEntry?.url
    }

    static func resolveURL(_ raw: String?, relativeTo baseURL: URL?) -> URL? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let baseURL, let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            return resolved
        }
        return URL(string: trimmed)
    }
}

/// Reconciles local text input drafts with server-originated control sync commits so
/// rapid keystrokes (`"a"` -> `"ab"`) and CJK/IME compositions are never clobbered
/// while focused, while still ensuring any server-authoritative reset, rollback, or clear
/// immediately overrides the local draft.
struct FyreTextDraftState: Equatable {
    private static let maxUnacknowledgedEdits = 4_096

    var draftText: String = ""
    var hasLocalDraft: Bool = false
    var pendingLocalEdits: Int = 0
    private(set) var unacknowledgedEdits: [String] = []
    private(set) var lastSyncedServerRevision: UInt64 = 0
    private var expectingOptimisticSync: Bool = false

    /// Unacknowledged outbound text edits awaiting host echo.
    var recentSentTexts: [String] { unacknowledgedEdits }

    func displayedText(authoritative: String) -> String {
        hasLocalDraft ? draftText : authoritative
    }

    mutating func syncFromAuthoritative(_ text: String, serverSyncRevision: UInt64? = nil) {
        draftText = text
        hasLocalDraft = true
        pendingLocalEdits = 0
        unacknowledgedEdits.removeAll()
        if let serverSyncRevision {
            lastSyncedServerRevision = serverSyncRevision
        }
        expectingOptimisticSync = false
    }

    /// Records a local edit from SwiftUI `Binding.set`.
    /// Returns `true` when the edit should be dispatched to `session.editControl`.
    mutating func applyLocalEdit(
        _ newValue: String,
        authoritative: String,
        isDisabled: Bool,
        hasSession: Bool
    ) -> Bool {
        guard !isDisabled else { return false }
        let displayed = displayedText(authoritative: authoritative)
        guard newValue != displayed || newValue != authoritative else {
            return false
        }
        draftText = newValue
        hasLocalDraft = true

        guard hasSession else {
            pendingLocalEdits = 0
            unacknowledgedEdits.removeAll()
            expectingOptimisticSync = false
            return false
        }

        unacknowledgedEdits.append(newValue)
        if unacknowledgedEdits.count > Self.maxUnacknowledgedEdits {
            unacknowledgedEdits.removeFirst(unacknowledgedEdits.count - Self.maxUnacknowledgedEdits)
        }
        pendingLocalEdits = unacknowledgedEdits.count
        // FyreTabSession.editControl synchronously mirrors the edit onto node.controlState
        // without advancing `node.serverControlSyncRevision`.
        expectingOptimisticSync = (newValue != authoritative)
        return true
    }

    /// Reconciles an authoritative text observation using `node.serverControlSyncRevision`.
    mutating func handleAuthoritativeChange(
        _ updatedText: String,
        isFocused: Bool,
        serverSyncRevision: UInt64
    ) {
        if !isFocused {
            syncFromAuthoritative(updatedText, serverSyncRevision: serverSyncRevision)
            return
        }

        if serverSyncRevision == lastSyncedServerRevision {
            // Local optimistic mirror from `FyreTabSession.editControl` (not a server commit).
            if expectingOptimisticSync && updatedText == draftText {
                expectingOptimisticSync = false
                return
            }
            if hasLocalDraft && updatedText == draftText {
                return
            }
            // Detached / direct attribute mutation outside FyreNodeStore with no pending echoes.
            if unacknowledgedEdits.isEmpty {
                syncFromAuthoritative(updatedText, serverSyncRevision: serverSyncRevision)
            }
            return
        }

        // Server-originated commit arrived (`serverControlSyncRevision` advanced).
        lastSyncedServerRevision = serverSyncRevision
        expectingOptimisticSync = false

        if let idx = unacknowledgedEdits.firstIndex(of: updatedText) {
            // Drain this acknowledged edit and any superseded earlier edits so subsequent
            // server rollbacks to earlier strings are recognized as authoritative resets.
            unacknowledgedEdits.removeSubrange(...idx)
            pendingLocalEdits = unacknowledgedEdits.count
            if unacknowledgedEdits.isEmpty && updatedText != draftText {
                draftText = updatedText
                hasLocalDraft = true
            }
            return
        }

        // Genuine external server reset/rollback/clear while focused.
        syncFromAuthoritative(updatedText, serverSyncRevision: serverSyncRevision)
    }

    mutating func handleAuthoritativeChange(_ updatedText: String, isFocused: Bool) {
        if !isFocused {
            syncFromAuthoritative(updatedText)
            return
        }
        if expectingOptimisticSync && updatedText == draftText {
            expectingOptimisticSync = false
            return
        }
        if let idx = unacknowledgedEdits.firstIndex(of: updatedText) {
            // Stale echoed commit from an earlier local edit — ignore so draft/IME is preserved.
            unacknowledgedEdits.removeSubrange(...idx)
            pendingLocalEdits = unacknowledgedEdits.count
            return
        }
        if updatedText == draftText {
            unacknowledgedEdits.removeAll()
            pendingLocalEdits = 0
            return
        }
        // Genuine external update while focused (not one of our in-flight echoes).
        syncFromAuthoritative(updatedText)
    }

    mutating func handleBlur() {
        pendingLocalEdits = 0
        unacknowledgedEdits.removeAll()
        expectingOptimisticSync = false
    }

    mutating func handleBlur(authoritative: String, serverSyncRevision: UInt64? = nil) {
        syncFromAuthoritative(authoritative, serverSyncRevision: serverSyncRevision)
    }
}

/// Applies `node.style`, `.disabled(node.isDisabled)`, and node/context environment
/// on structural elements rendered directly without an enclosing `NodeView`
/// (such as `<ToolbarItem>`, `<ToolbarItemGroup>`, `<ToolbarTitleMenu>`, `<Tab>`, and `<Picker>` sections).
@MainActor
struct FyreUnwrappedElementModifier: ViewModifier {
    let node: FyreNode

    @Environment(ModifierParser.self) private var modifierParser: ModifierParser?
    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var activeModifierParser: ModifierParser? {
        modifierParser ?? fyreContext.modifierParser ?? activeSession?.engine.modifierParser
    }

    private var modifierCollection: ModifierCollection {
        guard node.hasEffectiveStyle else {
            return .empty
        }
        let parsed = activeModifierParser?.parse(for: node)
            ?? ModifierParser.parseStatic(for: node)
        if parsed.hasIssues {
            FyreDiagnostics.reportModifierIssues(parsed, style: node.effectiveStyleDescription, on: node, session: activeSession)
        }
        return parsed.allAsViewModifiers
    }

    func body(content: Content) -> some View {
        let frozen = isFrozenSnapshot || fyreContext.isFrozenSnapshot
        let boundContext: FyreRenderContext = if fyreContext.isAttached {
            fyreContext.withNode(node).withFrozenSnapshot(frozen)
        } else {
            FyreRenderContext(
                session: activeSession,
                node: node,
                namespace: fyreContext.namespace,
                isFrozenSnapshot: frozen
            )
        }

        content
            .environment(\.fyreStackAxis, nil)
            .modifier(modifierCollection)
            .disabled(node.isDisabled)
            .environment(node)
            .environment(\.fyreContext, boundContext)
    }
}

// MARK: - Numeric Parsing Utilities

enum FyreNumberParsing {
    private static func isHexFloatLiteral(_ trimmed: String) -> Bool {
        var slice = trimmed[...]
        if slice.first == "+" || slice.first == "-" {
            slice = slice.dropFirst()
        }
        return slice.hasPrefix("0x") || slice.hasPrefix("0X")
    }

    static func parseDouble(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !isHexFloatLiteral(trimmed),
              let value = Double(trimmed),
              value.isFinite else {
            return nil
        }
        return value
    }

    static func parseFiniteCGFloat(_ raw: String?) -> CGFloat? {
        guard let value = parseDouble(raw) else { return nil }
        let cgValue = CGFloat(value)
        return cgValue.isFinite ? cgValue : nil
    }

    static func parseNonNegativeCGFloat(_ raw: String?) -> CGFloat? {
        guard let value = parseDouble(raw), value >= 0 else { return nil }
        let cgValue = CGFloat(value)
        return cgValue.isFinite ? cgValue : nil
    }

    /// Parses a finite decimal `Double` attribute on `node`, emitting `FYRE-ATTR-001`
    /// if the attribute is present, non-empty, and invalid (e.g. `NaN`, `inf`, hex float, or non-numeric).
    @MainActor
    static func parseFiniteDouble(
        node: FyreNode,
        attribute: String,
        session: FyreTabSession?
    ) -> Double? {
        guard let raw = node.attributeValue(for: attribute) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let value = parseDouble(trimmed) {
            return value
        }

        FyreDiagnostics.emit(
            severity: .warning,
            category: .attribute,
            code: "FYRE-ATTR-001",
            message: "Ignored invalid numeric attribute \(attribute)=\"\(trimmed)\" (expected a finite decimal number).",
            hint: "Provide a finite decimal number for '\(attribute)' instead of '\(trimmed)'.",
            node: node,
            session: session,
            dedupeKey: "attr-num:\(node.id):\(attribute):\(trimmed)",
            deferSessionRecord: true
        )
        return nil
    }

    /// Parses a finite non-negative `CGFloat` attribute on `node`, emitting `FYRE-ATTR-001`
    /// when invalid, negative, or out of finite `CGFloat` range.
    @MainActor
    static func parseNonNegativeCGFloat(
        node: FyreNode,
        attribute: String,
        session: FyreTabSession?,
        clampNegativeToZero: Bool = false
    ) -> CGFloat? {
        guard let value = parseFiniteDouble(node: node, attribute: attribute, session: session) else {
            return nil
        }
        if value < 0 {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: clampNegativeToZero
                    ? "Clamped negative attribute \(attribute)=\"\(value)\" to 0 (must be >= 0)."
                    : "Ignored negative attribute \(attribute)=\"\(value)\" (must be >= 0).",
                hint: "Provide a non-negative value (>= 0) for '\(attribute)'.",
                node: node,
                session: session,
                dedupeKey: "attr-nonneg:\(node.id):\(attribute):\(value)",
                deferSessionRecord: true
            )
            return clampNegativeToZero ? 0 : nil
        }

        let cgValue = CGFloat(value)
        guard cgValue.isFinite else {
            FyreDiagnostics.emit(
                severity: .warning,
                category: .attribute,
                code: "FYRE-ATTR-001",
                message: "Ignored out-of-range attribute \(attribute)=\"\(value)\" (exceeds finite CGFloat range).",
                hint: "Provide a smaller finite number for '\(attribute)'.",
                node: node,
                session: session,
                dedupeKey: "attr-cgfloat:\(node.id):\(attribute):\(value)",
                deferSessionRecord: true
            )
            return nil
        }
        return cgValue
    }
}

// MARK: - Date Parsing Utilities

enum FyreDateParsing {
    private static let fractionalISO8601Style = Date.ISO8601FormatStyle(
        includingFractionalSeconds: true,
        timeZone: .gmt
    )
    private static let standardISO8601Style = Date.ISO8601FormatStyle(
        includingFractionalSeconds: false,
        timeZone: .gmt
    )

    /// Gregorian calendar pinned to the current local time zone and POSIX locale so
    /// ISO-8601 `yyyy-MM-dd` dates never drift under non-Gregorian user calendars
    /// (e.g. Buddhist, Japanese, or Islamic).
    static var gregorianLocalCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Calendar.current.timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    /// Parses ISO-8601 timestamps (including fractional seconds, lowercase `t`/`z`, UTC `Z`,
    /// numeric offsets, Elixir space-separated timestamps, naive datetimes treated as UTC,
    /// and exact `yyyy-MM-dd` calendar dates).
    static func parseISO8601DateTime(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var normalized = trimmed
        if normalized.count >= 11 {
            let idx = normalized.index(normalized.startIndex, offsetBy: 10)
            let sep = normalized[idx]
            if sep == " " || sep == "t" {
                normalized.replaceSubrange(idx...idx, with: "T")
            }
        }
        if normalized.contains("T"), normalized.hasSuffix("z") {
            let lastIdx = normalized.index(before: normalized.endIndex)
            normalized.replaceSubrange(lastIdx...lastIdx, with: "Z")
        }

        if let date = try? fractionalISO8601Style.parse(normalized) {
            return date
        }

        if let date = try? standardISO8601Style.parse(normalized) {
            return date
        }

        if normalized.contains("T"), !hasTimezoneSuffix(normalized) {
            let utcString = normalized + "Z"
            if let date = try? fractionalISO8601Style.parse(utcString) {
                return date
            }
            if let date = try? standardISO8601Style.parse(utcString) {
                return date
            }
        }

        // Only fall back to local calendar date when the string is an exact 10-char `yyyy-MM-dd`.
        if normalized.count == 10,
           let components = parseCalendarDateComponents(normalized),
           let date = gregorianLocalCalendar.date(from: components) {
            return date
        }

        return nil
    }

    /// Formats a `Date` as an ISO-8601 UTC string (e.g. `2023-03-14T15:19:26Z`).
    static func formatISO8601DateTime(_ date: Date) -> String {
        standardISO8601Style.format(date)
    }

    /// Parses an exact 10-character `yyyy-MM-dd` date string into Gregorian `DateComponents`
    /// compatible with `SwiftUI.MultiDatePicker`, rejecting impossible dates such as `2024-02-31`
    /// or `2023-02-29`.
    static func parseCalendarDateComponents(_ raw: String) -> DateComponents? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 10 else { return nil }

        let parts = trimmed.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[2].allSatisfy({ $0.isASCII && $0.isNumber }),
              let year = Int(parts[0]),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day) else {
            return nil
        }

        let calendar = gregorianLocalCalendar
        guard let date = calendar.date(from: DateComponents(calendar: calendar, year: year, month: month, day: day)) else {
            return nil
        }
        let resolved = calendar.dateComponents([.calendar, .era, .year, .month, .day], from: date)
        guard resolved.year == year, resolved.month == month, resolved.day == day else {
            return nil
        }
        return resolved
    }

    /// Parses a date bound for `MultiDatePicker` (exact `yyyy-MM-dd` in local Gregorian calendar,
    /// or full ISO-8601 timestamp preserving time and timezone).
    static func parseCalendarDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count == 10 {
            guard let components = parseCalendarDateComponents(trimmed) else {
                return nil
            }
            return gregorianLocalCalendar.date(from: components)
        }
        return parseISO8601DateTime(trimmed)
    }

    /// Formats `DateComponents` into Gregorian ISO-8601 `yyyy-MM-dd`.
    static func formatCalendarDate(_ components: DateComponents) -> String? {
        let gregorian = gregorianLocalCalendar
        if let sourceCalendar = components.calendar, sourceCalendar.identifier != .gregorian {
            if let date = sourceCalendar.date(from: components) {
                let resolved = gregorian.dateComponents([.year, .month, .day], from: date)
                if let year = resolved.year, let month = resolved.month, let day = resolved.day {
                    return String(format: "%04d-%02d-%02d", year, month, day)
                }
            }
            return nil
        }
        if let year = components.year, let month = components.month, let day = components.day {
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
        if let date = (components.calendar ?? gregorian).date(from: components) {
            let resolved = gregorian.dateComponents([.year, .month, .day], from: date)
            if let year = resolved.year, let month = resolved.month, let day = resolved.day {
                return String(format: "%04d-%02d-%02d", year, month, day)
            }
        }
        return nil
    }

    private static func hasTimezoneSuffix(_ isoString: String) -> Bool {
        guard let tIndex = isoString.firstIndex(of: "T") else { return false }
        let timePart = isoString[isoString.index(after: tIndex)...]
        return timePart.hasSuffix("Z") || timePart.hasSuffix("z")
            || timePart.contains("+") || timePart.contains("-")
    }
}

// MARK: - CSS Color Parsing Utilities

enum FyreCSSColor {
    /// Parses CSS hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`), `rgb()`, `rgba()`,
    /// `hsl()`, `hsla()`, or unified named CSS/SwiftUI colors into normalized sRGB RGBA components,
    /// or `nil` if invalid.
    static func parseRGBA(from cssValue: String) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)? {
        let trimmed = cssValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower.hasPrefix("#") {
            return parseHex(String(lower.dropFirst()))
        } else if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            return parseRGBFunction(lower)
        } else if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return parseHSLFunction(lower)
        } else if let named = namedColorRGBA(for: lower) {
            return named
        } else {
            return parseHex(lower)
        }
    }

    /// Looks up a lowercased CSS or `system-*` named color in normalized sRGB RGBA.
    static func namedColorRGBA(for lowercasedName: String) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat)? {
        let key = lowercasedName.hasPrefix("system-")
            ? String(lowercasedName.dropFirst(7))
            : lowercasedName
        return namedColors[key]
    }

    /// Parses CSS hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`), `rgb()`, `rgba()`,
    /// or basic named CSS colors into an sRGB `CGColor` (falling back to opaque black on invalid input).
    static func cgColor(from cssValue: String, supportsOpacity: Bool = true) -> CGColor {
        let rgba = parseRGBA(from: cssValue) ?? (0, 0, 0, 1)
        let alpha = supportsOpacity ? clamp(rgba.3) : 1.0
        return CGColor(
            srgbRed: clamp(rgba.0),
            green: clamp(rgba.1),
            blue: clamp(rgba.2),
            alpha: alpha
        )
    }

    /// Serializes a `CGColor` into CSS `#RRGGBB` or `#RRGGBBAA`.
    static func cssValue(from color: CGColor, supportsOpacity: Bool) -> String {
        let targetSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let converted = color.converted(to: targetSpace, intent: .defaultIntent, options: nil) ?? color
        guard let components = converted.components, !components.isEmpty else {
            return "#000000"
        }

        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat

        if components.count >= 3 {
            r = clamp(components[0])
            g = clamp(components[1])
            b = clamp(components[2])
            a = components.count >= 4 ? clamp(components[3]) : clamp(converted.alpha)
        } else {
            let gray = clamp(components[0])
            r = gray
            g = gray
            b = gray
            a = components.count >= 2 ? clamp(components[1]) : clamp(converted.alpha)
        }

        let ri = Int((r * 255.0).rounded())
        let gi = Int((g * 255.0).rounded())
        let bi = Int((b * 255.0).rounded())
        let ai = Int((a * 255.0).rounded())

        if supportsOpacity && ai < 255 {
            return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
        } else {
            return String(format: "#%02X%02X%02X", ri, gi, bi)
        }
    }

    static func parseHex(_ hex: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard !hex.isEmpty,
              hex.count == 3 || hex.count == 4 || hex.count == 6 || hex.count == 8,
              hex.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = UInt64(hex, radix: 16) else {
            return nil
        }

        switch hex.count {
        case 3:
            let r = CGFloat(((value & 0xF00) >> 8) * 17) / 255.0
            let g = CGFloat(((value & 0x0F0) >> 4) * 17) / 255.0
            let b = CGFloat((value & 0x00F) * 17) / 255.0
            return (r, g, b, 1.0)
        case 4:
            let r = CGFloat(((value & 0xF000) >> 12) * 17) / 255.0
            let g = CGFloat(((value & 0x0F00) >> 8) * 17) / 255.0
            let b = CGFloat(((value & 0x00F0) >> 4) * 17) / 255.0
            let a = CGFloat((value & 0x000F) * 17) / 255.0
            return (r, g, b, a)
        case 6:
            let r = CGFloat((value & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((value & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(value & 0x0000FF) / 255.0
            return (r, g, b, 1.0)
        case 8:
            let r = CGFloat((value & 0xFF000000) >> 24) / 255.0
            let g = CGFloat((value & 0x00FF0000) >> 16) / 255.0
            let b = CGFloat((value & 0x0000FF00) >> 8) / 255.0
            let a = CGFloat(value & 0x000000FF) / 255.0
            return (r, g, b, a)
        default:
            return nil
        }
    }

    static func parseRGBFunction(_ value: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard let (tokens, slashAlphaPart) = splitColorFunctionArguments(value, prefixes: ["rgb(", "rgba("]) else {
            return nil
        }

        guard let r = parseChannel(tokens[0]),
              let g = parseChannel(tokens[1]),
              let b = parseChannel(tokens[2]) else {
            return nil
        }

        let alphaToken = slashAlphaPart ?? (tokens.count == 4 ? tokens[3] : nil)
        let a: CGFloat
        if let alphaToken {
            guard let parsedAlpha = parseAlpha(alphaToken) else { return nil }
            a = parsedAlpha
        } else {
            a = 1.0
        }

        return (r, g, b, a)
    }

    static func parseHSLFunction(_ value: String) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard let (tokens, slashAlphaPart) = splitColorFunctionArguments(value, prefixes: ["hsl(", "hsla("]) else {
            return nil
        }

        guard let hueDegrees = parseHueDegrees(tokens[0]),
              let saturation = parseHSLPercentOrNumber(tokens[1]),
              let lightness = parseHSLPercentOrNumber(tokens[2]) else {
            return nil
        }

        let alphaToken = slashAlphaPart ?? (tokens.count == 4 ? tokens[3] : nil)
        let a: CGFloat
        if let alphaToken {
            guard let parsedAlpha = parseAlpha(alphaToken) else { return nil }
            a = parsedAlpha
        } else {
            a = 1.0
        }

        let rgba = hslToRGBA(
            hueDegrees: hueDegrees,
            saturation: saturation,
            lightness: lightness,
            alpha: Double(a)
        )
        return (
            CGFloat(rgba.r),
            CGFloat(rgba.g),
            CGFloat(rgba.b),
            CGFloat(rgba.a)
        )
    }

    /// Converts CSS HSL components (`hueDegrees` in degrees, `saturation` and `lightness` in `0...1`,
    /// `alpha` in `0...1`) into clamped sRGB RGBA components in `0...1`.
    static func hslToRGBA(
        hueDegrees: Double,
        saturation: Double,
        lightness: Double,
        alpha: Double
    ) -> (r: Double, g: Double, b: Double, a: Double) {
        var h = hueDegrees.truncatingRemainder(dividingBy: 360.0)
        if h < 0 {
            h += 360.0
        }
        let s = min(max(saturation.isFinite ? saturation : 0.0, 0.0), 1.0)
        let l = min(max(lightness.isFinite ? lightness : 0.0, 0.0), 1.0)
        let a = min(max(alpha.isFinite ? alpha : 0.0, 0.0), 1.0)

        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0

        let (r1, g1, b1): (Double, Double, Double)
        switch h {
        case 0..<60:
            (r1, g1, b1) = (c, x, 0)
        case 60..<120:
            (r1, g1, b1) = (x, c, 0)
        case 120..<180:
            (r1, g1, b1) = (0, c, x)
        case 180..<240:
            (r1, g1, b1) = (0, x, c)
        case 240..<300:
            (r1, g1, b1) = (x, 0, c)
        default:
            (r1, g1, b1) = (c, 0, x)
        }

        return (
            Double(clampDoubleToUnit(r1 + m)),
            Double(clampDoubleToUnit(g1 + m)),
            Double(clampDoubleToUnit(b1 + m)),
            a
        )
    }

    private static func splitColorFunctionArguments(
        _ value: String,
        prefixes: [String]
    ) -> (tokens: [String], slashAlpha: String?)? {
        let lower = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasSuffix(")"),
              prefixes.contains(where: { lower.hasPrefix($0) }),
              let openParen = lower.firstIndex(of: "("),
              openParen < lower.index(before: lower.endIndex) else {
            return nil
        }

        let inner = String(lower[lower.index(after: openParen)..<lower.index(before: lower.endIndex)])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let colorPart: String
        let slashAlphaPart: String?
        if let slashIndex = inner.firstIndex(of: "/") {
            let afterSlash = String(inner[inner.index(after: slashIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !afterSlash.isEmpty, !afterSlash.contains("/") else { return nil }
            colorPart = String(inner[..<slashIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            slashAlphaPart = afterSlash
        } else {
            colorPart = inner
            slashAlphaPart = nil
        }

        let tokens: [String]
        if colorPart.contains(",") {
            guard slashAlphaPart == nil else { return nil }
            tokens = colorPart
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            let rawTokens = colorPart.split(whereSeparator: \.isWhitespace).map(String.init)
            var merged: [String] = []
            for token in rawTokens {
                if token == "%", let last = merged.popLast() {
                    merged.append(last + "%")
                } else {
                    merged.append(token)
                }
            }
            tokens = merged
        }

        guard tokens.count == 3 || (tokens.count == 4 && slashAlphaPart == nil) else {
            return nil
        }
        return (tokens, slashAlphaPart)
    }

    private static func parseHueDegrees(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("deg") {
            let num = String(trimmed.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            return FyreNumberParsing.parseDouble(num)
        }
        if trimmed.hasSuffix("grad") {
            let num = String(trimmed.dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = FyreNumberParsing.parseDouble(num) else { return nil }
            let deg = parsed * 0.9
            return deg.isFinite ? deg : nil
        }
        if trimmed.hasSuffix("rad") {
            let num = String(trimmed.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = FyreNumberParsing.parseDouble(num) else { return nil }
            let deg = parsed * (180.0 / Double.pi)
            return deg.isFinite ? deg : nil
        }
        if trimmed.hasSuffix("turn") {
            let num = String(trimmed.dropLast(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = FyreNumberParsing.parseDouble(num) else { return nil }
            let deg = parsed * 360.0
            return deg.isFinite ? deg : nil
        }
        return FyreNumberParsing.parseDouble(trimmed)
    }

    private static func parseHSLPercentOrNumber(_ token: String) -> Double? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("%") {
            let numberPart = String(trimmed.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pct = FyreNumberParsing.parseDouble(numberPart) else { return nil }
            return min(max(pct / 100.0, 0.0), 1.0)
        }
        guard let num = FyreNumberParsing.parseDouble(trimmed) else { return nil }
        return min(max(num / 100.0, 0.0), 1.0)
    }

    private static func parseChannel(_ token: String) -> CGFloat? {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pct = FyreNumberParsing.parseDouble(numberPart) else { return nil }
            return clampDoubleToUnit(pct / 100.0)
        }
        guard let num = FyreNumberParsing.parseDouble(token) else { return nil }
        return clampDoubleToUnit(num / 255.0)
    }

    private static func parseAlpha(_ token: String) -> CGFloat? {
        if token.hasSuffix("%") {
            let numberPart = String(token.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pct = FyreNumberParsing.parseDouble(numberPart) else { return nil }
            return clampDoubleToUnit(pct / 100.0)
        }
        guard let num = FyreNumberParsing.parseDouble(token) else { return nil }
        return clampDoubleToUnit(num)
    }

    private static func clampDoubleToUnit(_ value: Double) -> CGFloat {
        guard value.isFinite else { return 0.0 }
        return CGFloat(min(max(value, 0.0), 1.0))
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    private static let namedColors: [String: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
        "transparent": (0, 0, 0, 0),
        "clear": (0, 0, 0, 0),
        "black": (0, 0, 0, 1),
        "white": (1, 1, 1, 1),
        "red": (1, 0, 0, 1),
        "green": (0, 128.0 / 255.0, 0, 1),
        "lime": (0, 1, 0, 1),
        "blue": (0, 0, 1, 1),
        "yellow": (1, 1, 0, 1),
        "orange": (1, 165.0 / 255.0, 0, 1),
        "purple": (128.0 / 255.0, 0, 128.0 / 255.0, 1),
        "pink": (1, 192.0 / 255.0, 203.0 / 255.0, 1),
        "gray": (128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "grey": (128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "silver": (192.0 / 255.0, 192.0 / 255.0, 192.0 / 255.0, 1),
        "cyan": (0, 1, 1, 1),
        "aqua": (0, 1, 1, 1),
        "magenta": (1, 0, 1, 1),
        "fuchsia": (1, 0, 1, 1),
        "brown": (165.0 / 255.0, 42.0 / 255.0, 42.0 / 255.0, 1),
        "indigo": (75.0 / 255.0, 0, 130.0 / 255.0, 1),
        "mint": (0, 199.0 / 255.0, 190.0 / 255.0, 1),
        "teal": (0, 128.0 / 255.0, 128.0 / 255.0, 1),
        "maroon": (128.0 / 255.0, 0, 0, 1),
        "navy": (0, 0, 128.0 / 255.0, 1),
        "olive": (128.0 / 255.0, 128.0 / 255.0, 0, 1),
    ]
}

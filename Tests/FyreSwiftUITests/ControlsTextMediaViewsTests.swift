import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

@Suite("Controls, Text, Media & Shapes Views Tests", .serialized)
@MainActor
struct ControlsTextMediaViewsTests {

    // MARK: - Helpers

    private func captureDiagnostics(
        during body: @MainActor () -> Void
    ) async -> [FyreDiagnosticEvent] {
        await TestGlobalStateGate.withDiagnosticsIsolation(
            minimumSeverity: .warning,
            resetDeduplication: true
        ) {
            var captured: [FyreDiagnosticEvent] = []
            let token = FyreDiagnostics.addObserver { event in
                captured.append(event)
            }
            defer { FyreDiagnostics.removeObserver(token) }
            body()
            // Drain deferred `Task { @MainActor in notifyObservers(event) }` deliveries.
            await Task.yield()
            await Task.yield()
            return captured
        }
    }

    // MARK: - 1. FyreDateParsing

    @Test("FyreDateParsing parses valid ISO-8601 timestamps including lowercase t/z and fractional seconds")
    func dateParsingValidISOAndLowercaseT() throws {
        let standard = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14T15:19:26Z"))
        let lowercaseT = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14t15:19:26Z"))
        let lowercaseBoth = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14t15:19:26z"))
        let spaceSeparated = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14 15:19:26"))
        let fractional = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14t15:19:26.500z"))

        #expect(standard == lowercaseT)
        #expect(standard == lowercaseBoth)
        #expect(standard == spaceSeparated)
        #expect(abs(fractional.timeIntervalSince(standard) - 0.5) < 0.001)
        #expect(FyreDateParsing.formatISO8601DateTime(standard) == "2024-03-14T15:19:26Z")
    }

    @Test("FyreDateParsing rejects impossible calendar dates (Feb 31, non-leap Feb 29) and trailing garbage")
    func dateParsingRejectsRolloverAndGarbage() {
        #expect(FyreDateParsing.parseCalendarDateComponents("2024-02-31") == nil)
        #expect(FyreDateParsing.parseCalendarDateComponents("2023-02-29") == nil)
        #expect(FyreDateParsing.parseCalendarDateComponents("2024-04-31") == nil)
        #expect(FyreDateParsing.parseCalendarDateComponents("2024-03-14garbage") == nil)
        #expect(FyreDateParsing.parseCalendarDateComponents("2024-03-14T15:19:26Z") == nil)

        #expect(FyreDateParsing.parseISO8601DateTime("2024-02-31") == nil)
        #expect(FyreDateParsing.parseISO8601DateTime("2023-02-29") == nil)
        #expect(FyreDateParsing.parseISO8601DateTime("2024-03-14garbage") == nil)
        #expect(FyreDateParsing.parseCalendarDate("2024-02-31") == nil)
        #expect(FyreDateParsing.parseCalendarDate("2024-03-14garbage") == nil)

        // Valid leap day succeeds.
        let leapDay = FyreDateParsing.parseCalendarDateComponents("2024-02-29")
        #expect(leapDay?.year == 2024)
        #expect(leapDay?.month == 2)
        #expect(leapDay?.day == 29)
    }

    @Test("FyreDateParsing.parseCalendarDate preserves full ISO-8601 timestamps instead of truncating to date prefix")
    func parseCalendarDatePreservesISOTimestamps() throws {
        let iso = try #require(FyreDateParsing.parseISO8601DateTime("2024-03-14T15:19:26Z"))
        let parsed = try #require(FyreDateParsing.parseCalendarDate("2024-03-14T15:19:26Z"))
        #expect(parsed == iso)

        // Exact 10-char calendar date still resolves to local midnight.
        let dateOnly = try #require(FyreDateParsing.parseCalendarDate("2024-03-14"))
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: dateOnly)
        #expect(comps.year == 2024)
        #expect(comps.month == 3)
        #expect(comps.day == 14)
        #expect(comps.hour == 0)
        #expect(comps.minute == 0)
        #expect(comps.second == 0)
    }

    // MARK: - 2. FyreNumberParsing

    @Test("FyreNumberParsing rejects hex floats, NaN, Infinity, and emits FYRE-ATTR-001 via diagnostic overloads")
    func numberParsingValidationAndDiagnostics() async {
        #expect(FyreNumberParsing.parseDouble("42.5") == 42.5)
        #expect(FyreNumberParsing.parseDouble(" -12.25 ") == -12.25)
        #expect(FyreNumberParsing.parseDouble("1e3") == 1000.0)

        // Reject hex floats and non-finite numbers.
        #expect(FyreNumberParsing.parseDouble("0x10") == nil)
        #expect(FyreNumberParsing.parseDouble("0X1p4") == nil)
        #expect(FyreNumberParsing.parseDouble("+0x1.fp2") == nil)
        #expect(FyreNumberParsing.parseDouble("-0x10p0") == nil)
        #expect(FyreNumberParsing.parseDouble("NaN") == nil)
        #expect(FyreNumberParsing.parseDouble("inf") == nil)
        #expect(FyreNumberParsing.parseDouble("-infinity") == nil)
        #expect(FyreNumberParsing.parseNonNegativeCGFloat("-1") == nil)
        #expect(FyreNumberParsing.parseNonNegativeCGFloat("0x10") == nil)

        let node = FyreNode(
            id: 90_101,
            kind: .element,
            tagName: "Slider",
            attributes: [
                "value": "NaN",
                "hex": "0x1p4",
                "neg": "-8",
            ]
        )
        let events = await captureDiagnostics {
            #expect(FyreNumberParsing.parseFiniteDouble(node: node, attribute: "value", session: nil) == nil)
            #expect(FyreNumberParsing.parseFiniteDouble(node: node, attribute: "hex", session: nil) == nil)
            #expect(FyreNumberParsing.parseNonNegativeCGFloat(node: node, attribute: "neg", session: nil, clampNegativeToZero: true) == 0)
        }
        let attrEvents = events.filter { $0.code == "FYRE-ATTR-001" }
        #expect(attrEvents.count == 3)
    }

    // MARK: - 3. FyreCSSColor & ColorView

    @Test("FyreCSSColor and SwiftUI.Color reject malformed hex literals (#-f-f-f, #0x1234, #   f00) and invalid CSS strings")
    func cssColorRejectsMalformedHexAndRGB() {
        let invalidHexes = ["#-f-f-f", "#0x1234", "#   f00", "#+ff0000", "#12345", "#gggggg", "#"]
        for bad in invalidHexes {
            #expect(SwiftUI.Color(fromCSSHex: bad) == nil, "Expected Color(fromCSSHex: \(bad)) to be nil")
            #expect(SwiftUI.Color(fromNamedOrCSSHex: bad) == nil, "Expected Color(fromNamedOrCSSHex: \(bad)) to be nil")
            #expect(FyreCSSColor.parseRGBA(from: bad) == nil, "Expected FyreCSSColor.parseRGBA(\(bad)) to be nil")
        }

        let invalidRGBs = ["rgb(255, 0, 0 / 0.5)", "RGB(255, 0)", "rgba(0xFF, 0, 0, 1)", "rgb(255, 0, 0"]
        for bad in invalidRGBs {
            #expect(SwiftUI.Color(fromCSSRGB: bad) == nil, "Expected Color(fromCSSRGB: \(bad)) to be nil")
            #expect(SwiftUI.Color(fromNamedOrCSSHex: bad) == nil, "Expected Color(fromNamedOrCSSHex: \(bad)) to be nil")
            #expect(FyreCSSColor.parseRGBA(from: bad) == nil, "Expected FyreCSSColor.parseRGBA(\(bad)) to be nil")
        }
    }

    @Test("SwiftUI.Color and FyreCSSColor support case-insensitive RGB/RGBA, slash syntax, whitespace before %, named colors, and HSB decoding")
    func cssColorValidFormatsAndOpacityClamping() throws {
        let env = EnvironmentValues()

        let rawRgbUpper = SwiftUI.Color(fromNamedOrCSSHex: "RGB(255, 0, 128)")
        let rgbUpper = try #require(rawRgbUpper)
        let resolvedUpper = rgbUpper.resolve(in: env)
        #expect(abs(resolvedUpper.red - 1.0) < 0.01)
        #expect(abs(resolvedUpper.green - 0.0) < 0.01)
        #expect(abs(resolvedUpper.blue - (128.0 / 255.0)) < 0.02)
        #expect(abs(resolvedUpper.opacity - 1.0) < 0.01)

        let rawRgbSlashPercent = SwiftUI.Color(fromCSSRGB: "RGBA(100 % 50 % 0 % / 50 %)")
        let rgbSlashPercent = try #require(rawRgbSlashPercent)
        let resolvedSlash = rgbSlashPercent.resolve(in: env)
        #expect(abs(resolvedSlash.red - 1.0) < 0.01)
        #expect(abs(resolvedSlash.green - 0.5) < 0.02)
        #expect(abs(resolvedSlash.blue - 0.0) < 0.01)
        #expect(abs(resolvedSlash.opacity - 0.5) < 0.02)

        // Lowercased named color lookup.
        #expect(SwiftUI.Color(fromNamedOrCSSHex: "BLUE") == .blue)
        #expect(SwiftUI.Color(fromNamedOrCSSHex: "AccentColor") == .accentColor)

        // Color Decodable supports default sRGB, HSB, and clamps opacity to 0...1.
        let hsbJSON = Data(#"{"hue": 0.5, "saturation": 0.8, "brightness": 0.9, "opacity": 2.5}"#.utf8)
        let decodedHSB = try JSONDecoder().decode(SwiftUI.Color.self, from: hsbJSON)
        #expect(abs(decodedHSB.resolve(in: env).opacity - 1.0) < 0.01)

        let rgbDefaultSpaceJSON = Data(#"{"red": 1.0, "green": 0.0, "blue": 0.0, "opacity": -0.5}"#.utf8)
        let decodedRGB = try JSONDecoder().decode(SwiftUI.Color.self, from: rgbDefaultSpaceJSON)
        #expect(abs(decodedRGB.resolve(in: env).opacity - 0.0) < 0.01)

        // ParseStrategy trimming & dot-prefix stripping.
        #expect(try RGBColorSpaceParseStrategy().parse(" .displayP3 ") == .displayP3)
        #expect(try ButtonRoleParseStrategy().parse(" .destructive ") == .destructive)
        #expect(try RoundedCornerStyleParseStrategy().parse(" .continuous ") == .continuous)
        #expect(try AxisParseStrategy().parse(" .vertical ") == .vertical)
        #expect(try DateStyleParseStrategy().parse(" .relative ") == .relative)
    }

    // MARK: - 4. FyreTextDraftState (P0-15 / H8)

    @Test("FyreTextDraftState preserves rapid typing and CJK/IME composition against stale echoed commits")
    func textDraftStateProtectsRapidTypingAndIME() {
        var state = FyreTextDraftState()
        state.syncFromAuthoritative("")

        // User types "a", then "ab" rapidly while focused.
        #expect(state.applyLocalEdit("a", authoritative: "", isDisabled: false, hasSession: true) == true)
        #expect(state.displayedText(authoritative: "a") == "a")
        // Optimistic sync for "a" arrives.
        state.handleAuthoritativeChange("a", isFocused: true)

        #expect(state.applyLocalEdit("ab", authoritative: "a", isDisabled: false, hasSession: true) == true)
        #expect(state.displayedText(authoritative: "ab") == "ab")
        // Optimistic sync for "ab" arrives.
        state.handleAuthoritativeChange("ab", isFocused: true)

        // Stale host echo for "a" arrives while focused — MUST NOT clobber "ab"!
        state.handleAuthoritativeChange("a", isFocused: true)
        #expect(state.displayedText(authoritative: "a") == "ab")

        // Final host echo for "ab" arrives.
        state.handleAuthoritativeChange("ab", isFocused: true)
        #expect(state.displayedText(authoritative: "ab") == "ab")
        #expect(state.pendingLocalEdits == 0)

        // CJK/IME multi-step composition is never clobbered by earlier echoed frames.
        #expect(state.applyLocalEdit("に", authoritative: "ab", isDisabled: false, hasSession: true) == true)
        state.handleAuthoritativeChange("に", isFocused: true)
        #expect(state.applyLocalEdit("にほ", authoritative: "に", isDisabled: false, hasSession: true) == true)
        state.handleAuthoritativeChange("にほ", isFocused: true)
        #expect(state.applyLocalEdit("にほんご", authoritative: "にほ", isDisabled: false, hasSession: true) == true)
        state.handleAuthoritativeChange("にほんご", isFocused: true)
        state.handleAuthoritativeChange("に", isFocused: true)
        state.handleAuthoritativeChange("にほ", isFocused: true)
        #expect(state.displayedText(authoritative: "にほ") == "にほんご")

        // Disabled edit and unchanged edit do not dispatch.
        #expect(state.applyLocalEdit("blocked", authoritative: "にほんご", isDisabled: true, hasSession: true) == false)
        #expect(state.applyLocalEdit("にほんご", authoritative: "にほんご", isDisabled: false, hasSession: true) == false)

        // Genuine external reset while focused (not in recentSentTexts) updates draft.
        state.handleAuthoritativeChange("", isFocused: true)
        #expect(state.displayedText(authoritative: "") == "")

        // Unfocused authoritative change syncs immediately.
        state.handleBlur()
        state.handleAuthoritativeChange("server-value", isFocused: false)
        #expect(state.displayedText(authoritative: "server-value") == "server-value")
    }

    // MARK: - 5. TextView Inline Link & Comment Normalization

    @Test("TextView inline <Link> preserves parentheses in URLs, avoids Markdown injection, and keeps inline spacing")
    func textViewInlineLinkAvoidsMarkdownInjection() throws {
        let labelText = FyreNode(id: 90_202, kind: .text, textValue: " Swift [v6]* _raw_ ")
        let linkNode = FyreNode(
            id: 90_201,
            kind: .element,
            tagName: "Link",
            attributes: [
                "destination": "https://en.wikipedia.org/wiki/Swift_(programming_language)",
            ],
            children: [labelText]
        )

        let attributed = TextView.inlineLinkAttributedString(for: linkNode, baseURL: nil)
        #expect(String(attributed.characters) == " Swift [v6]* _raw_ ")
        let expectedURL = try #require(URL(string: "https://en.wikipedia.org/wiki/Swift_(programming_language)"))
        #expect(attributed.runs.first?.link == expectedURL)

        // Relative inline link resolves against base URL.
        let relativeLink = FyreNode(
            id: 90_203,
            kind: .element,
            tagName: "Link",
            attributes: ["href": "/docs/api(v2)"],
            children: [FyreNode(id: 90_204, kind: .text, textValue: "API")]
        )
        let base = try #require(URL(string: "https://fyre.local/guide/intro"))
        let relAttributed = TextView.inlineLinkAttributedString(for: relativeLink, baseURL: base)
        #expect(relAttributed.runs.first?.link?.absoluteString == "https://fyre.local/docs/api(v2)")
    }

    // MARK: - 6. ShapeView

    @Test("ShapeView parseCornerSize rejects booleans, clamps negative values with diagnostics, and ignores style modifier chain for cornerStyle")
    func shapeViewCornerSizeAndStyleNoCollision() async {
        // Reject CFBoolean in JSON cornerSize.
        #expect(SwiftUI.RoundedRectangle.parseCornerSize(#"{"width": true, "height": 12}"#) == nil)
        #expect(SwiftUI.RoundedRectangle.parseCornerSize(#"{"width": 12, "height": false}"#) == nil)
        #expect(SwiftUI.RoundedRectangle.parseCornerSize(#"{"width": 8, "height": 16}"#) == CGSize(width: 8, height: 16))
        #expect(SwiftUI.RoundedRectangle.parseCornerSize("10, 20") == CGSize(width: 10, height: 20))

        // Style modifier attribute must NOT be parsed as cornerStyle; negative cornerWidth clamps to 0 instead of falling back.
        let rectNode = FyreNode(
            id: 90_301,
            kind: .element,
            tagName: "RoundedRectangle",
            attributes: [
                "cornerRadius": "14",
                "cornerWidth": "-6",
                "style": "fill(.blue).frame(width: 40, height: 40)",
            ]
        )
        let events = await captureDiagnostics {
            let rect = SwiftUI.RoundedRectangle(fyreNode: rectNode)
            #expect(rect.cornerSize.width == 0)
            #expect(rect.cornerSize.height == 14)
            #expect(rect.style == .circular)
        }
        #expect(events.contains { $0.code == "FYRE-ATTR-001" && $0.message.contains("cornerWidth") })

        let capsuleNode = FyreNode(
            id: 90_302,
            kind: .element,
            tagName: "Capsule",
            attributes: [
                "cornerStyle": " .continuous ",
                "style": "fill(.mint)",
            ]
        )
        let capsule = SwiftUI.Capsule(fyreNode: capsuleNode)
        #expect(capsule.style == .continuous)
    }

    // MARK: - 7. Slider, Stepper, Toggle, DatePicker, MultiDatePicker, Picker, ShareLink, AsyncImage, ImageView

    @Test("Slider and Stepper normalize ranges, validate step, emit FYRE-ATTR-001, and never freeze attribute bounds into controlState")
    func sliderAndStepperEdgeCases() async {
        // Slider with only min="50" defaults upperBound to 51 (not flipping into 1...50).
        let minOnlySlider = FyreNode(
            id: 90_401,
            kind: .element,
            tagName: "Slider",
            attributes: ["min": "50"]
        )
        #expect(Slider.resolveBounds(for: minOnlySlider, session: nil) == 50.0...51.0)

        // Adversarial NaN + inverted bounds + oversized step emits FYRE-ATTR-001 and degrades safely.
        let badSlider = FyreNode(
            id: 90_402,
            kind: .element,
            tagName: "Slider",
            attributes: [
                "value": "NaN",
                "lowerBound": "100",
                "upperBound": "0",
                "step": "200",
            ]
        )
        let sliderEvents = await captureDiagnostics {
            let bounds = Slider.resolveBounds(for: badSlider, session: nil)
            #expect(bounds == 0.0...100.0)
            #expect(Slider.resolveStep(for: badSlider, in: bounds, session: nil) == nil)
            #expect(Slider.resolveCurrentValue(for: badSlider, in: bounds, session: nil) == 0.0)
        }
        #expect(sliderEvents.filter { $0.code == "FYRE-ATTR-001" }.count >= 3)

        // P0-16: Attribute-sourced min/max/step are NOT frozen into controlState on user edit.
        let attrSlider = FyreNode(
            id: 90_403,
            kind: .element,
            tagName: "Slider",
            attributes: ["lowerBound": "0", "upperBound": "100", "step": "5"]
        )
        #expect(Slider.updatedControlState(for: attrSlider, value: 25) == .numeric(value: 25, min: nil, max: nil, step: nil))
        #expect(Stepper.updatedControlState(for: attrSlider, value: 30) == .numeric(value: 30, min: nil, max: nil, step: nil))

        // ControlState-sourced min/max/step ARE preserved when present.
        let stateSlider = FyreNode(
            id: 90_404,
            kind: .element,
            tagName: "Slider",
            controlState: .numeric(value: 10, min: 0, max: 50, step: 2)
        )
        #expect(Slider.updatedControlState(for: stateSlider, value: 12) == .numeric(value: 12, min: 0, max: 50, step: 2))
        #expect(Stepper.updatedControlState(for: stateSlider, value: 12) == .numeric(value: 12, min: 0, max: 50, step: 2))
    }

    @Test("Toggle respects explicit isOn=\"false\" over checked=\"true\"")
    func toggleExplicitIsOnFalseTakesPrecedence() {
        let node = FyreNode(
            id: 90_501,
            kind: .element,
            tagName: "Toggle",
            attributes: ["isOn": "false", "checked": "true"]
        )
        #expect(Toggle.resolveIsOn(for: node) == false)

        let checkedOnly = FyreNode(
            id: 90_502,
            kind: .element,
            tagName: "Toggle",
            attributes: ["checked": "true"]
        )
        #expect(Toggle.resolveIsOn(for: checkedOnly) == true)
    }

    @Test("DatePicker clamping and MultiDatePicker equal start/end single-day range")
    func datePickerClampingAndMultiDatePickerSingleDay() throws {
        let d1 = try #require(FyreDateParsing.parseISO8601DateTime("2026-06-01T00:00:00Z"))
        let d2 = try #require(FyreDateParsing.parseISO8601DateTime("2026-06-10T00:00:00Z"))
        let before = try #require(FyreDateParsing.parseISO8601DateTime("2026-05-01T00:00:00Z"))
        let after = try #require(FyreDateParsing.parseISO8601DateTime("2026-07-01T00:00:00Z"))

        #expect(DatePicker.clampDate(before, lower: d1, upper: d2) == d1)
        #expect(DatePicker.clampDate(after, lower: d1, upper: d2) == d2)

        // MultiDatePicker: start == end restricts to that single day [start, start + 1 day) instead of unbounded.
        let singleDayStart = try #require(FyreDateParsing.parseCalendarDate("2026-06-15"))
        let expectedEnd = try #require(Calendar.current.date(byAdding: .day, value: 1, to: singleDayStart))
        let constraint = MultiDatePicker.resolveDateRange(start: singleDayStart, end: singleDayStart)
        #expect(constraint == .range(singleDayStart..<expectedEnd))
    }

    @Test("AsyncImage resolves relative url/src and classifies empty vs invalid URLs cleanly")
    func asyncImageURLResolution() throws {
        let baseURL = try #require(URL(string: "https://fyre.local/gallery/index"))

        let relativeNode = FyreNode(
            id: 90_601,
            kind: .element,
            tagName: "AsyncImage",
            attributes: ["url": "", "src": "/images/banner.png"]
        )
        #expect(AsyncImage.resolveURL(for: relativeNode, baseURL: baseURL) == .valid(try #require(URL(string: "https://fyre.local/images/banner.png"))))

        let emptyNode = FyreNode(
            id: 90_602,
            kind: .element,
            tagName: "AsyncImage",
            attributes: ["url": "   "]
        )
        #expect(AsyncImage.resolveURL(for: emptyNode, baseURL: baseURL) == .empty)

        let invalidNode = FyreNode(
            id: 90_603,
            kind: .element,
            tagName: "AsyncImage",
            attributes: ["url": "http://[invalid host"]
        )
        #expect(AsyncImage.resolveURL(for: invalidNode, baseURL: baseURL) == .invalid(raw: "http://[invalid host"))
    }

    @Test("Picker recursively unwraps untagged Group and preserves Section structure")
    func pickerRecursiveGroupUnwrappingAndSections() {
        let optA = FyreNode(id: 90_701, kind: .element, tagName: "Text", attributes: ["tag": "a"])
        let optB = FyreNode(id: 90_702, kind: .element, tagName: "Text", attributes: ["tag": "b"])
        let innerGroup = FyreNode(id: 90_703, kind: .element, tagName: "Group", children: [optA])
        let outerGroup = FyreNode(id: 90_704, kind: .element, tagName: "Group", children: [innerGroup])
        let header = FyreNode(id: 90_705, kind: .element, tagName: "Text", attributes: ["template": "header"])
        let section = FyreNode(id: 90_706, kind: .element, tagName: "Section", children: [header, optB])

        let items = Picker.collectItems(from: [outerGroup, section])
        #expect(items.count == 2)

        if case let .option(_, node) = items[0] {
            #expect(node.id == optA.id)
        } else {
            Issue.record("Expected first item to be unwrapped option A")
        }

        if case let .section(_, _, options, headers, _) = items[1] {
            #expect(options.map(\.id) == [optB.id])
            #expect(headers.map(\.id) == [header.id])
        } else {
            Issue.record("Expected second item to be preserved Section")
        }
    }

    @Test("ShareLink handles uppercase URL schemes and subset preview matching with extra unused previews")
    func shareLinkUppercaseSchemeAndSubsetPreviews() {
        #expect(ShareLink.parsedShareURL(from: "HTTPS://fyre.dev/docs")?.absoluteString == "HTTPS://fyre.dev/docs")
        #expect(ShareLink.parsedShareURL(from: "HTTP://") == nil)

        let previewImage = FyreNode(
            id: 90_801,
            kind: .element,
            tagName: "Image",
            attributes: ["template": "image", "systemName": "star.fill"]
        )
        let usedPreview = FyreNode(
            id: 90_802,
            kind: .element,
            tagName: "SharePreview",
            attributes: ["item": "https://fyre.dev", "title": "Fyre"],
            children: [previewImage]
        )
        // Extra unused preview with no image should NOT strip image from the referenced item.
        let unusedPreview = FyreNode(
            id: 90_803,
            kind: .element,
            tagName: "SharePreview",
            attributes: ["item": "https://unused.example", "title": "Unused"]
        )
        let shareNode = FyreNode(
            id: 90_804,
            kind: .element,
            tagName: "ShareLink",
            attributes: ["item": "https://fyre.dev"],
            children: [usedPreview, unusedPreview]
        )

        let branch = ShareLink.resolvePreviews(for: ["https://fyre.dev"], in: shareNode)
        if case .imageOnly = branch {
            // Expected!
        } else {
            Issue.record("Expected .imageOnly preview branch when referenced item has image")
        }
    }

    @Test("ImageView resolvedLabel skips comment and whitespace-only text children")
    func imageViewResolvedLabelSkipsCommentsAndWhitespace() {
        let comment = FyreNode(id: 90_901, kind: .comment, textValue: "ignored comment")
        let whitespace = FyreNode(id: 90_902, kind: .text, textValue: "   \n  ")
        let label = FyreNode(id: 90_903, kind: .text, textValue: "Accessibility Title")
        let imageNode = FyreNode(
            id: 90_904,
            kind: .element,
            tagName: "Image",
            attributes: ["name": "hero"],
            children: [comment, whitespace, label]
        )

        #expect(ImageView(node: imageNode).resolvedLabel(using: nil) != nil)
    }

    @Test("Interactive controls and media views render safely via ImageRenderer including adversarial and disabled states")
    func viewsRenderSafelyViaImageRenderer() async {
        let registry = FyreElementRegistry.standard()
        let host = ProgrammaticMockHost()
        let engine = FyreEngine(host: host, registry: registry)

        let root = FyreNode(
            id: 91_000,
            kind: .element,
            tagName: "VStack",
            children: [
                FyreNode(id: 91_001, kind: .element, tagName: "Button", attributes: ["disabled": "true"], children: [
                    FyreNode(id: 91_002, kind: .element, tagName: "Text", attributes: ["verbatim": "Disabled Button"])
                ]),
                FyreNode(id: 91_003, kind: .element, tagName: "TextFieldLink", attributes: ["prompt": "Enter Name"]),
                FyreNode(id: 91_004, kind: .element, tagName: "Link", attributes: ["destination": ""], children: [
                    FyreNode(id: 91_005, kind: .element, tagName: "Text", attributes: ["verbatim": "Broken Link"])
                ]),
                FyreNode(id: 91_006, kind: .element, tagName: "AsyncImage", attributes: [
                    "url": "http://[invalid",
                    "style": "resizable().frame(width: 60, height: 40).clipShape(.rect(cornerRadius: 8))",
                ]),
                FyreNode(id: 91_007, kind: .element, tagName: "Gauge", attributes: ["value": "NaN", "min": "50"]),
                FyreNode(id: 91_008, kind: .element, tagName: "ProgressView", attributes: [
                    "timerInterval:start": "2026-06-10T00:00:00Z",
                    "timerInterval:end": "2026-06-01T00:00:00Z",
                ]),
                FyreNode(id: 91_009, kind: .element, tagName: "NamespaceContext", attributes: ["id": ""], children: [
                    FyreNode(id: 91_010, kind: .element, tagName: "Color", attributes: ["name": "RGB(10, 20, 30)", "opacity": "2.0"])
                ]),
                FyreNode(id: 91_011, kind: .element, tagName: "ContentUnavailableView", attributes: ["image": "", "description": ""], children: [
                    FyreNode(id: 91_012, kind: .element, tagName: "Text", attributes: ["verbatim": "Nothing here"])
                ]),
                FyreNode(id: 91_013, kind: .element, tagName: "Label", attributes: ["systemImage": ""], children: [
                    FyreNode(id: 91_014, kind: .element, tagName: "Text", attributes: ["verbatim": "Plain Label"])
                ]),
            ]
        )

        let events = await captureDiagnostics {
            let renderer = ImageRenderer(
                content: VStack(node: root)
                    .environment(engine)
                    .environment(engine.modifierParser)
                    .environment(\.fyreContext, FyreRenderContext(session: nil, engine: engine))
                    .frame(width: 400, height: 600)
            )
            #expect(renderer.cgImage != nil)
        }
        #expect(events.contains { $0.code == "FYRE-ATTR-001" })
    }
}

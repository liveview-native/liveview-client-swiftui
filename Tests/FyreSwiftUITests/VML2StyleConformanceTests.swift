import Foundation
import Observation
import SwiftUI
import Synchronization
import Testing
@testable import FyreBridge
@testable import FyreSwiftUI

@MainActor
@Suite("VML 2.0 Style Conformance (Lane 1)")
struct VML2StyleConformanceTests {

    private func makeParser() -> ModifierParser {
        ModifierParser(registry: .standard())
    }

    private func makeNode(
        id: FyreNodeID = 1,
        tagName: String = "VStack",
        attributes: [String: String] = [:]
    ) -> FyreNode {
        FyreNode(id: id, kind: .element, tagName: tagName, attributes: attributes)
    }

    private func approxEqual(_ a: Double, _ b: Double, tolerance: Double = 0.015) -> Bool {
        abs(a - b) <= tolerance
    }

    // MARK: - 1. Template Slot Symbols (:slotName)

    @Test(":slotName syntax parses into .slot AST and formats cleanly")
    func slotSymbolASTAndFormatting() throws {
        let expr = try #require(ModifierSyntaxParser.parseExpression(":badge"))
        #expect(expr == .slot("badge"))
        #expect(expr.trimmedDescription == ":badge")

        // ViewReference accepts both :slotName and backward-compatible bare identifier.
        let slotRef = try #require(ViewReference(syntax: .slot("badge")))
        #expect(slotRef.reference == "badge")

        let legacyRef = try #require(ViewReference(syntax: .identifier("badge")))
        #expect(legacyRef.reference == "badge")

        // Reject invalid / binding / empty slot names.
        #expect(ViewReference(syntax: .slot("")) == nil)
        #expect(ViewReference(syntax: .slot("$bad")) == nil)
        #expect(ViewReference(syntax: .identifier("$show")) == nil)
        #expect(ModifierSyntaxParser.parseExpression(":$show") == nil)
        #expect(ModifierSyntaxParser.parseExpression(":123") == nil)
        #expect(ModifierSyntaxParser.parseExpression(": badge") == nil)
    }

    @Test(":slotName works across overlay, background, sheet, and alert modifiers alongside bare identifiers")
    func slotSymbolInViewModifiers() throws {
        let parser = makeParser()

        // overlay(alignment: .topTrailing, content: :badge)
        let overlayParsed = parser.parse("overlay(alignment: .topTrailing, content: :badge)")
        #expect(!overlayParsed.hasIssues, "Unexpected issues: \(overlayParsed.issues)")
        let overlayMod = try #require(overlayParsed.modifiers.first?.viewModifier?.modifier as? OverlayModifier)
        guard case .overlayWithSwiftUICoreAlignmentView(let alignment, let content) = overlayMod else {
            Issue.record("Expected overlay(alignment:content:), got \(overlayMod)")
            return
        }
        #expect(alignment == .topTrailing)
        #expect(content.reference == "badge")

        // Backward-compat bare identifier in overlay
        let legacyOverlay = parser.parse("overlay(alignment: .topTrailing, content: badge)")
        #expect(!legacyOverlay.hasIssues)
        let legacyOverlayMod = try #require(legacyOverlay.modifiers.first?.viewModifier?.modifier as? OverlayModifier)
        guard case .overlayWithSwiftUICoreAlignmentView(_, let legacyContent) = legacyOverlayMod else {
            Issue.record("Expected legacy overlay(alignment:content:), got \(legacyOverlayMod)")
            return
        }
        #expect(legacyContent.reference == "badge")

        // background(content: :bg)
        let bgParsed = parser.parse("background(content: :bg)")
        #expect(!bgParsed.hasIssues, "Unexpected issues: \(bgParsed.issues)")
        let bgMod = try #require(bgParsed.modifiers.first?.viewModifier?.modifier as? BackgroundModifier)
        guard case .backgroundWithSwiftUICoreAlignmentView(_, let bgContent) = bgMod else {
            Issue.record("Expected background(alignment:content:), got \(bgMod)")
            return
        }
        #expect(bgContent.reference == "bg")

        // sheet(isPresented: $show, content: :sheet)
        let sheetParsed = parser.parse("sheet(isPresented: $show, content: :sheet)")
        #expect(!sheetParsed.hasIssues, "Unexpected issues: \(sheetParsed.issues)")
        let sheetMod = try #require(sheetParsed.modifiers.first?.viewModifier?.modifier as? SheetModifier)
        guard case .isPresented(let isPresented, let sheetContent) = sheetMod else {
            Issue.record("Expected sheet(isPresented:content:), got \(sheetMod)")
            return
        }
        #expect(isPresented.attributeName == "show")
        #expect(sheetContent.reference == "sheet")

        // alert('Delete?', isPresented: $show, actions: :actions, message: :msg)
        let alertParsed = parser.parse("alert('Delete?', isPresented: $show, actions: :actions, message: :msg)")
        #expect(!alertParsed.hasIssues, "Unexpected issues: \(alertParsed.issues)")
        let alertMod = try #require(alertParsed.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        guard case .titleIsPresentedActionsMessage(let title, let alertBinding, let actions, let message) = alertMod else {
            Issue.record("Expected alert with actions & message, got \(alertMod)")
            return
        }
        #expect(title == "Delete?")
        #expect(alertBinding.attributeName == "show")
        #expect(actions.reference == "actions")
        #expect(message.reference == "msg")
    }

    // MARK: - 2. attr(name [type(<type>)][, fallback])

    @Test("attr() syntax parses all type hints, hyphenated names, fallbacks, and rejects invalid type hints")
    func attrSyntaxParsing() throws {
        let simple = try #require(ModifierSyntaxParser.parseExpression("attr(pad)"))
        #expect(simple == .attr(name: "pad", typeHint: nil, fallback: nil))
        #expect(simple.trimmedDescription == "attr(pad)")

        let hyphenated = try #require(ModifierSyntaxParser.parseExpression("attr(font-size type(<length>), 16)"))
        #expect(hyphenated == .attr(name: "font-size", typeHint: .length, fallback: .integer(16)))
        #expect(hyphenated.trimmedDescription == "attr(font-size type(<length>), 16)")

        let ariaAttr = try #require(ModifierSyntaxParser.parseExpression("attr(aria-label type(<string>), 'Close')"))
        #expect(ariaAttr == .attr(name: "aria-label", typeHint: .string, fallback: .string("Close", raw: "'Close'")))

        let dataAttr = try #require(ModifierSyntaxParser.parseExpression("attr(data-item-2 type(<integer>), 3)"))
        #expect(dataAttr == .attr(name: "data-item-2", typeHint: .integer, fallback: .integer(3)))

        let namedType = try #require(ModifierSyntaxParser.parseExpression("attr(type type(<string>), 'default')"))
        #expect(namedType == .attr(name: "type", typeHint: .string, fallback: .string("default", raw: "'default'")))

        // Every ModifierAttrType parses cleanly.
        for attrType in ModifierAttrType.allCases {
            let expr = try #require(ModifierSyntaxParser.parseExpression("attr(val type(<\(attrType.rawValue)>))"))
            #expect(expr == .attr(name: "val", typeHint: attrType, fallback: nil))
        }

        // Invalid type hint emits FYRE-MOD-004 and skips the bad call while allowing following modifiers to recover.
        let invalidTypeResult = ModifierSyntaxParser.parseChains(from: "padding(attr(x type(<bogus>), 10)).opacity(0.5)")
        #expect(invalidTypeResult.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(invalidTypeResult.calls.count == 1)
        #expect(invalidTypeResult.calls.first?.name == "opacity")

        // Missing attribute name or malformed type(...) emits FYRE-MOD-004.
        let emptyAttr = ModifierSyntaxParser.parseChains(from: "padding(attr())")
        #expect(emptyAttr.calls.isEmpty)
        #expect(emptyAttr.issues.contains { $0.code == "FYRE-MOD-004" })

        let missingAngle = ModifierSyntaxParser.parseChains(from: "padding(attr(x type(length)))")
        #expect(missingAngle.calls.isEmpty)
        #expect(missingAngle.issues.contains { $0.code == "FYRE-MOD-004" })
    }

    @Test("attr() resolves every ModifierAttrType (<string>, <number>, <integer>, <length>, <angle>, <color>, <url>, <boolean>)")
    func attrResolvesAllTypeHints() throws {
        let parser = makeParser()
        let node = makeNode(attributes: [
            "title": "42",
            "alpha": "0.35",
            "lines": "3",
            "padPt": "24pt",
            "padPx": "12px",
            "rotDeg": "45deg",
            "rotNum": "-30",
            "rotExpr": ".degrees(60)",
            "hexColor": "#ff0000",
            "rgbColor": "rgb(0, 128, 255)",
            "hslColor": "hsl(120, 100%, 50%)",
            "namedColor": "blue",
            "docURL": "https://example.com/guide",
            "isOffTrue": "true",
            "isOffOne": "1",
            "isOffZero": "0",
        ])

        // <string> keeps numeric attribute values as String
        let strParsed = parser.parse("navigationTitle(attr(title type(<string>)))", resolvingAttributesOf: node)
        #expect(!strParsed.hasIssues, "Unexpected issues: \(strParsed.issues)")
        let navMod = try #require(strParsed.modifiers.first?.viewModifier?.modifier as? NavigationTitleModifier)
        switch navMod {
        case .navigationTitleWithSwiftUICoreText(let resolvedText):
            #expect(resolvedText == SwiftUI.Text(verbatim: "42"))
        case .navigationTitleWithString(let resolvedTitle):
            #expect(resolvedTitle == "42")
        default:
            Issue.record("Expected navigationTitle text/string, got \(navMod)")
        }

        // <number>
        let numParsed = parser.parse("opacity(attr(alpha type(<number>)))", resolvingAttributesOf: node)
        #expect(!numParsed.hasIssues)
        let opacityMod = try #require(numParsed.modifiers.first?.viewModifier?.modifier as? OpacityModifier)
        guard case .opacity(let opacityVal) = opacityMod else {
            Issue.record("Expected opacity, got \(opacityMod)")
            return
        }
        #expect(approxEqual(opacityVal, 0.35, tolerance: 0.0001))

        // <integer>
        let intParsed = parser.parse("lineLimit(attr(lines type(<integer>)))", resolvingAttributesOf: node)
        #expect(!intParsed.hasIssues)
        let lineLimitMod = try #require(intParsed.modifiers.first?.viewModifier?.modifier as? LineLimitModifier)
        guard case .lineLimitWithSwiftIntOptional(let limitAny) = lineLimitMod,
              let limitVal = limitAny as? Int? else {
            Issue.record("Expected lineLimit(Int?), got \(lineLimitMod)")
            return
        }
        #expect(limitVal == 3)

        // <length> (pt and px suffixes)
        let padPtParsed = parser.parse("padding(attr(padPt type(<length>)))", resolvingAttributesOf: node)
        #expect(!padPtParsed.hasIssues)
        let padPtMod = try #require(padPtParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let padPt) = padPtMod else {
            Issue.record("Expected padding(CGFloat), got \(padPtMod)")
            return
        }
        #expect(padPt == 24)

        let padPxParsed = parser.parse("padding(attr(padPx type(<length>)))", resolvingAttributesOf: node)
        #expect(!padPxParsed.hasIssues)
        let padPxMod = try #require(padPxParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let padPx) = padPxMod else {
            Issue.record("Expected padding(CGFloat), got \(padPxMod)")
            return
        }
        #expect(padPx == 12)

        // <angle> (deg suffix, bare number, and .degrees(...) expression)
        for (attrName, expectedDeg) in [("rotDeg", 45.0), ("rotNum", -30.0), ("rotExpr", 60.0)] {
            let angleParsed = parser.parse("rotationEffect(attr(\(attrName) type(<angle>)))", resolvingAttributesOf: node)
            #expect(!angleParsed.hasIssues, "Unexpected issues for \(attrName): \(angleParsed.issues)")
            let rotMod = try #require(angleParsed.modifiers.first?.viewModifier?.modifier as? RotationEffectModifier)
            guard case .rotationEffect(let angle, _) = rotMod else {
                Issue.record("Expected rotationEffect, got \(rotMod)")
                return
            }
            #expect(approxEqual(angle.degrees, expectedDeg, tolerance: 0.0001))
        }

        // <color> (#hex, rgb, hsl, named)
        for attrName in ["hexColor", "rgbColor", "hslColor", "namedColor"] {
            let colorParsed = parser.parse("foregroundStyle(attr(\(attrName) type(<color>)))", resolvingAttributesOf: node)
            #expect(!colorParsed.hasIssues, "Unexpected issues for \(attrName): \(colorParsed.issues)")
            #expect(colorParsed.modifiers.first?.viewModifier?.modifier is ForegroundStyleModifier)
        }

        // <url>
        let urlParsed = parser.parse("navigationDocument(attr(docURL type(<url>)))", resolvingAttributesOf: node)
        #expect(!urlParsed.hasIssues, "Unexpected issues: \(urlParsed.issues)")
        let docMod = try #require(urlParsed.modifiers.first?.viewModifier?.modifier as? NavigationDocumentModifier)
        guard case .navigationDocument(let resolvedURL) = docMod else {
            Issue.record("Expected navigationDocument(URL), got \(docMod)")
            return
        }
        #expect(resolvedURL.absoluteString == "https://example.com/guide")

        // <boolean> ("true", "1", "0")
        for (attrName, expected) in [("isOffTrue", true), ("isOffOne", true), ("isOffZero", false)] {
            let boolParsed = parser.parse("disabled(attr(\(attrName) type(<boolean>)))", resolvingAttributesOf: node)
            #expect(!boolParsed.hasIssues, "Unexpected issues for \(attrName): \(boolParsed.issues)")
            let disabledMod = try #require(boolParsed.modifiers.first?.viewModifier?.modifier as? DisabledModifier)
            guard case .disabled(let flag) = disabledMod else {
                Issue.record("Expected disabled(Bool), got \(disabledMod)")
                return
            }
            #expect(flag == expected)
        }
    }

    @Test("attr() supports untyped smart conversion, fallbacks, nested fallbacks, and missing-attribute FYRE-MOD-002 diagnostics")
    func attrFallbacksAndMissingDiagnostics() throws {
        let parser = makeParser()
        let node = makeNode(tagName: "Text", attributes: [
            "pad": "18",
            "alpha": "0.6",
            "tint": "#00ff00",
            "invalidLen": "not-a-length",
            "secondaryPad": "20",
        ])

        // Untyped smart conversion (integer, float, #hex)
        let smartParsed = parser.parse(
            "padding(attr(pad)).opacity(attr(alpha)).foregroundStyle(attr(tint))",
            resolvingAttributesOf: node
        )
        #expect(!smartParsed.hasIssues, "Unexpected issues: \(smartParsed.issues)")
        #expect(smartParsed.modifiers.count == 3)

        // Fallback used when attribute is missing
        let fallbackParsed = parser.parse(
            "padding(attr(missingPad type(<length>), 16))",
            resolvingAttributesOf: node
        )
        #expect(!fallbackParsed.hasIssues, "Unexpected issues: \(fallbackParsed.issues)")
        let padMod = try #require(fallbackParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let fallbackPad) = padMod else {
            Issue.record("Expected fallback padding 16, got \(padMod)")
            return
        }
        #expect(fallbackPad == 16)

        // Nested attr() inside fallback resolves recursively
        let nestedFallback = parser.parse(
            "padding(attr(primaryPad type(<length>), attr(secondaryPad type(<length>), 8)))",
            resolvingAttributesOf: node
        )
        #expect(!nestedFallback.hasIssues)
        let nestedPadMod = try #require(nestedFallback.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let nestedPad) = nestedPadMod else {
            Issue.record("Expected nested fallback padding 20, got \(nestedPadMod)")
            return
        }
        #expect(nestedPad == 20)

        // Invalid typed value falls back to fallback expression cleanly
        let invalidTypedFallback = parser.parse(
            "padding(attr(invalidLen type(<length>), 14))",
            resolvingAttributesOf: node
        )
        #expect(!invalidTypedFallback.hasIssues)
        let fallbackLenMod = try #require(invalidTypedFallback.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let lenVal) = fallbackLenMod else {
            Issue.record("Expected fallback padding 14, got \(fallbackLenMod)")
            return
        }
        #expect(lenVal == 14)

        // Missing attribute with NO fallback emits FYRE-MOD-002 warning diagnostic
        let missingParsed = parser.parse("padding(attr(missingPad))", resolvingAttributesOf: node)
        #expect(missingParsed.hasIssues)
        #expect(missingParsed.allAsViewModifiers.modifiers.isEmpty)
        #expect(missingParsed.issues.contains {
            $0.code == "FYRE-MOD-002"
                && $0.message.contains("missingPad")
                && $0.message.contains("<Text>")
        })
    }

    @Test("attr() establishes @Observable tracking on node.attributes and updates reactively when mutated")
    func attrReactiveObservationAndMutation() throws {
        let parser = makeParser()
        let node = makeNode(attributes: ["pad": "10", "style": "padding(attr(pad type(<length>), 4))"])

        let observedInvalidation = Mutex(false)
        let initialParsed = withObservationTracking {
            parser.parse(node.style ?? "", resolvingAttributesOf: node)
        } onChange: {
            observedInvalidation.withLock { $0 = true }
        }

        let initialPadMod = try #require(initialParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let initialValue) = initialPadMod else {
            Issue.record("Expected initial padding 10, got \(initialPadMod)")
            return
        }
        #expect(initialValue == 10)
        #expect(!observedInvalidation.withLock { $0 })

        // Mutate the referenced attribute -> triggers Observation onChange and produces new value on re-parse.
        node.attributes["pad"] = "32"
        #expect(observedInvalidation.withLock { $0 })

        let updatedParsed = parser.parse(node.style ?? "", resolvingAttributesOf: node)
        #expect(!updatedParsed.hasIssues)
        let updatedPadMod = try #require(updatedParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let updatedValue) = updatedPadMod else {
            Issue.record("Expected updated padding 32, got \(updatedPadMod)")
            return
        }
        #expect(updatedValue == 32)

        // Removing the attribute falls back to default 4.
        node.attributes.removeValue(forKey: "pad")
        let fallbackParsed = parser.parse(node.style ?? "", resolvingAttributesOf: node)
        #expect(!fallbackParsed.hasIssues)
        let fallbackMod = try #require(fallbackParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let fallbackValue) = fallbackMod else {
            Issue.record("Expected fallback padding 4, got \(fallbackMod)")
            return
        }
        #expect(fallbackValue == 4)

        // Fast-path check: styles without `attr(` use the LRU cache even when resolvingAttributesOf is provided.
        let beforeCount = parser.cacheCount
        _ = parser.parse("padding(12)", resolvingAttributesOf: node)
        #expect(parser.cacheCount == beforeCount + 1)
    }

    @Test("attr() supports legacy two-way NodeBinding compatibility in sheet() and alert()")
    func attrTwoWayNodeBindingCompatibility() throws {
        let parser = makeParser()

        // NodeBinding(syntax:) accepts both $identifier and attr(name)
        let attrBinding = try #require(NodeBinding<Bool>(syntax: .attr(name: "showSheet", typeHint: nil, fallback: nil)))
        #expect(attrBinding.attributeName == "showSheet")
        #expect(attrBinding.eventName == "showSheetChanged")
        #expect(NodeBinding<Bool>(syntax: .attr(name: "", typeHint: nil, fallback: nil)) == nil)

        // 1. sheet(isPresented: attr(showSheet), content: :sheet) with showSheet absent (omitted when false)
        let nodeWithoutAttr = makeNode(attributes: [:])
        let sheetAbsent = parser.parse(
            "sheet(isPresented: attr(showSheet), content: :sheet)",
            resolvingAttributesOf: nodeWithoutAttr
        )
        #expect(!sheetAbsent.hasIssues, "Expected zero warnings for two-way attr() binding, got: \(sheetAbsent.issues)")
        let sheetMod1 = try #require(sheetAbsent.modifiers.first?.viewModifier?.modifier as? SheetModifier)
        guard case .isPresented(let binding1, let content1) = sheetMod1 else {
            Issue.record("Expected SheetModifier.isPresented, got \(sheetMod1)")
            return
        }
        #expect(binding1.attributeName == "showSheet")
        #expect(content1.reference == "sheet")

        // 2. sheet(isPresented: attr(showSheet), content: :sheet) with showSheet="true"
        let nodeWithTrue = makeNode(attributes: ["showSheet": "true"])
        let sheetPresent = parser.parse(
            "sheet(isPresented: attr(showSheet), content: :sheet)",
            resolvingAttributesOf: nodeWithTrue
        )
        #expect(!sheetPresent.hasIssues, "Unexpected issues: \(sheetPresent.issues)")
        let sheetMod2 = try #require(sheetPresent.modifiers.first?.viewModifier?.modifier as? SheetModifier)
        guard case .isPresented(let binding2, let content2) = sheetMod2 else {
            Issue.record("Expected SheetModifier.isPresented, got \(sheetMod2)")
            return
        }
        #expect(binding2.attributeName == "showSheet")
        #expect(content2.reference == "sheet")

        // 3. Mixed static attr(title) + two-way binding attr(show) in alert(...)
        let alertNode = makeNode(attributes: ["title": "Confirm Delete", "show": "false"])
        let alertParsed = parser.parse(
            "alert(attr(title), isPresented: attr(show), actions: :actions)",
            resolvingAttributesOf: alertNode
        )
        #expect(!alertParsed.hasIssues, "Unexpected issues: \(alertParsed.issues)")
        let alertMod = try #require(alertParsed.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        guard case .titleIsPresentedActions(let title, let alertBinding, let actions) = alertMod else {
            Issue.record("Expected AlertModifier.titleIsPresentedActions, got \(alertMod)")
            return
        }
        #expect(title == "Confirm Delete")
        #expect(alertBinding.attributeName == "show")
        #expect(actions.reference == "actions")

        // 4. Mixed fallback attr(title, 'Default') + omitted binding attr(show) + :msg in alert(...)
        let alertFallbackNode = makeNode(attributes: [:])
        let alertFallbackParsed = parser.parse(
            "alert(attr(title, 'Default Title'), isPresented: attr(show), actions: :actions, message: :msg)",
            resolvingAttributesOf: alertFallbackNode
        )
        #expect(!alertFallbackParsed.hasIssues, "Unexpected issues: \(alertFallbackParsed.issues)")
        let alertFallbackMod = try #require(alertFallbackParsed.modifiers.first?.viewModifier?.modifier as? AlertModifier)
        guard case .titleIsPresentedActionsMessage(let fbTitle, let fbBinding, let fbActions, let fbMsg) = alertFallbackMod else {
            Issue.record("Expected AlertModifier.titleIsPresentedActionsMessage, got \(alertFallbackMod)")
            return
        }
        #expect(fbTitle == "Default Title")
        #expect(fbBinding.attributeName == "show")
        #expect(fbActions.reference == "actions")
        #expect(fbMsg.reference == "msg")
    }

    @Test("parseStatic and explicitStyleStringTag resolve attr() on nodes")
    func parseStaticAndStyleTagResolveAttr() throws {
        let node = makeNode(attributes: [
            "itemTag": "tab-settings",
            "style": "tag(attr(itemTag type(<string>)))",
        ])

        #expect(node.hasExplicitStyleTag())
        #expect(node.explicitStyleStringTag() == "tab-settings")

        let staticParsed = ModifierParser.parseStatic(
            "padding(attr(pad type(<length>), 8))",
            resolvingAttributesOf: node
        )
        #expect(!staticParsed.hasIssues)
        let padMod = try #require(staticParsed.modifiers.first?.viewModifier?.modifier as? PaddingModifier)
        guard case .paddingWithCoreFoundationCGFloat(let value) = padMod else {
            Issue.record("Expected padding 8, got \(padMod)")
            return
        }
        #expect(value == 8)
    }

    // MARK: - 3. Single-Quoted Strings, CSS Colors, .mix(), and Degree Angles

    @Test("Single-quoted strings parse with escape sequences and reject unterminated literals with FYRE-MOD-004")
    func singleQuotedStrings() throws {
        let parser = makeParser()

        let simple = parser.parse("navigationTitle('Login')")
        #expect(!simple.hasIssues, "Unexpected issues: \(simple.issues)")
        let navMod = try #require(simple.modifiers.first?.viewModifier?.modifier as? NavigationTitleModifier)
        switch navMod {
        case .navigationTitleWithSwiftUICoreText(let resolvedText):
            #expect(resolvedText == SwiftUI.Text(verbatim: "Login"))
        case .navigationTitleWithString(let title):
            #expect(title == "Login")
        default:
            Issue.record("Expected navigationTitle text/string, got \(navMod)")
        }

        // Escapes: \', \", \\, \n, \r, \t, \0, \u{...}
        let escapedExpr = try #require(
            ModifierSyntaxParser.parseExpression(#"'It\'s \"ok\" \\ \n\r\t\0\u{2605}'"#)
        )
        #expect(String(syntax: escapedExpr) == "It's \"ok\" \\ \n\r\t\0\u{2605}")

        // Unterminated single-quoted strings emit FYRE-MOD-004 and match double-quoted recovery rules.
        #expect(ModifierSyntaxParser.parseExpression("'unterminated") == nil)

        let unterminatedChain = ModifierSyntaxParser.parseChains(from: "padding(8).navigationTitle('unterminated")
        #expect(unterminatedChain.calls.first?.name == "padding")
        #expect(unterminatedChain.issues.contains { $0.code == "FYRE-MOD-004" })

        let unterminatedNewline = ModifierSyntaxParser.parseChains(from: "'unterminated\npadding(8)")
        #expect(unterminatedNewline.calls.map(\.name) == ["padding"])
        #expect(unterminatedNewline.issues.contains { $0.code == "FYRE-MOD-004" })

        let parsedUnterminated = parser.parse("padding(8).navigationTitle('unterminated")
        #expect(parsedUnterminated.hasIssues)
        #expect(parsedUnterminated.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(parsedUnterminated.allAsViewModifiers.modifiers.count == 1)
    }

    @Test("CSS hex, rgb/rgba, and hsl/hsla colors parse accurately and work in foregroundStyle, background, and fill")
    func cssColorsAndShapeStyles() throws {
        let parser = makeParser()
        let env = EnvironmentValues()

        // Hex formats: #RGB, #RGBA, #RRGGBB, #RRGGBBAA
        let hexCases: [(raw: String, r: Double, g: Double, b: Double, a: Double)] = [
            ("#f00", 1.0, 0.0, 0.0, 1.0),
            ("#0f08", 0.0, 1.0, 0.0, 136.0 / 255.0),
            ("#ff0000", 1.0, 0.0, 0.0, 1.0),
            ("#ff000080", 1.0, 0.0, 0.0, 128.0 / 255.0),
        ]

        for testCase in hexCases {
            let expr = try #require(ModifierSyntaxParser.parseExpression(testCase.raw))
            #expect(expr == .cssColor(testCase.raw))
            let color = try #require(Color(syntax: expr))
            let resolved = color.resolve(in: env)
            #expect(approxEqual(Double(resolved.red), testCase.r), "Red mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.green), testCase.g), "Green mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.blue), testCase.b), "Blue mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.opacity), testCase.a), "Alpha mismatch for \(testCase.raw)")
        }

        // Invalid hex lengths / characters are rejected cleanly
        for badHex in ["#1", "#12", "#12345", "#1234567", "#123456789", "#ff00gg"] {
            #expect(ModifierSyntaxParser.parseExpression(badHex) == nil, "Expected \(badHex) to be rejected")
        }

        // Functional CSS colors: rgb, rgba, hsl, hsla (including deg hue and bare/fractional saturation/lightness)
        let funcCases: [(raw: String, r: Double, g: Double, b: Double, a: Double)] = [
            ("rgb(255, 128, 0)", 1.0, 128.0 / 255.0, 0.0, 1.0),
            ("rgba(0, 128, 255, 0.5)", 0.0, 128.0 / 255.0, 1.0, 0.5),
            ("hsl(210, 80%, 50%)", 0.1, 0.5, 0.9, 1.0),
            ("hsl(210deg, 80%, 50%)", 0.1, 0.5, 0.9, 1.0),
            ("hsl(210, 80, 50)", 0.1, 0.5, 0.9, 1.0),
            ("hsl(210, 0.8, 0.5)", 0.1, 0.5, 0.9, 1.0),
            ("hsla(120, 100%, 50%, 0.4)", 0.0, 1.0, 0.0, 0.4),
        ]

        for testCase in funcCases {
            let expr = try #require(
                ModifierSyntaxParser.parseExpression(testCase.raw),
                "Failed to parse CSS color expression: \(testCase.raw)"
            )
            let color = try #require(Color(syntax: expr), "Color(syntax:) failed for \(testCase.raw)")
            let resolved = color.resolve(in: env)
            #expect(approxEqual(Double(resolved.red), testCase.r), "Red mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.green), testCase.g), "Green mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.blue), testCase.b), "Blue mismatch for \(testCase.raw)")
            #expect(approxEqual(Double(resolved.opacity), testCase.a), "Alpha mismatch for \(testCase.raw)")
        }

        // Work across foregroundStyle(...), background(...), and shape fill(...)
        let colorStyleExprs = [
            "#f00",
            "#ff0000",
            "#ff000080",
            "rgb(255, 128, 0)",
            "rgba(0, 128, 255, 0.5)",
            "hsl(210, 80%, 50%)",
            "hsla(120, 100%, 50%, 0.4)",
        ]

        for colorExpr in colorStyleExprs {
            let fg = parser.parse("foregroundStyle(\(colorExpr))")
            #expect(!fg.hasIssues, "foregroundStyle(\(colorExpr)) failed: \(fg.issues)")
            #expect(fg.modifiers.first?.viewModifier?.modifier is ForegroundStyleModifier)

            let bg = parser.parse("background(\(colorExpr))")
            #expect(!bg.hasIssues, "background(\(colorExpr)) failed: \(bg.issues)")
            #expect(bg.modifiers.first?.viewModifier?.modifier is BackgroundModifier)

            let fill = parser.parse("fill(\(colorExpr))")
            #expect(!fill.hasIssues, "fill(\(colorExpr)) failed: \(fill.issues)")
            let fillShapeMod = try #require(fill.modifiers.first?.shapeModifier)
            if case .view = fillShapeMod.shapeBody(content: SwiftUI.Circle()) {
                // Expected terminal fill view
            } else {
                Issue.record("Expected fill(\(colorExpr)) to produce a terminal shape view")
            }
        }
    }

    @Test("Color.mix(with:by:in:) parses iteratively with .opacity() and works in AnyShapeStyle modifiers")
    func colorMixModifierSupport() throws {
        let parser = makeParser()

        let mixExpressions = [
            ".blue.mix(with: .red, by: 0.5)",
            ".blue.mix(with: .red, by: 0.5, in: .perceptual)",
            ".blue.mix(with: .red, by: 0.5, in: .device)",
            ".blue.mix(with: .red, by: 0.5).opacity(0.8)",
            ".blue.opacity(0.8).mix(with: .red, by: 0.5)",
            "#0000ff.mix(with: #ff0000, by: 0.25)",
            "rgb(0, 0, 255).mix(with: hsl(0, 100%, 50%), by: 0.5)",
        ]

        for raw in mixExpressions {
            let expr = try #require(ModifierSyntaxParser.parseExpression(raw), "Failed to parse \(raw)")
            #expect(Color(syntax: expr) != nil, "Color(syntax:) failed for \(raw)")
            #expect(AnyShapeStyle(syntax: expr) != nil, "AnyShapeStyle(syntax:) failed for \(raw)")

            let fg = parser.parse("foregroundStyle(\(raw))")
            #expect(!fg.hasIssues, "foregroundStyle(\(raw)) failed: \(fg.issues)")

            let bg = parser.parse("background(\(raw))")
            #expect(!bg.hasIssues, "background(\(raw)) failed: \(bg.issues)")

            let fill = parser.parse("fill(\(raw))")
            #expect(!fill.hasIssues, "fill(\(raw)) failed: \(fill.issues)")
            let fillShapeMod = try #require(fill.modifiers.first?.shapeModifier)
            if case .view = fillShapeMod.shapeBody(content: SwiftUI.Circle()) {
                // Expected terminal fill view
            } else {
                Issue.record("Expected fill(\(raw)) to produce a terminal shape view")
            }
        }

        // Invalid mix calls rejected
        for invalidMix in [
            ".blue.mix(with: .red)",
            ".blue.mix(with: .red, by: .infinity)",
            ".blue.mix(with: .red, by: 0.5, in: .bogus)",
            ".blue.mix(.red, by: 0.5)",
        ] {
            let expr = try #require(ModifierSyntaxParser.parseExpression(invalidMix))
            #expect(Color(syntax: expr) == nil, "Expected \(invalidMix) to be rejected")
        }
    }

    @Test("Degree angle literals (45deg, 12.5deg, -90deg) work in Angle and rotationEffect")
    func degreeAngleLiterals() throws {
        let parser = makeParser()

        let posExpr = try #require(ModifierSyntaxParser.parseExpression("45deg"))
        #expect(posExpr == .angleDegrees(45.0, raw: "45deg"))
        #expect(posExpr.trimmedDescription == "45deg")
        #expect(Angle(syntax: posExpr) == .degrees(45))

        let floatExpr = try #require(ModifierSyntaxParser.parseExpression("12.5deg"))
        #expect(floatExpr == .angleDegrees(12.5, raw: "12.5deg"))
        #expect(Angle(syntax: floatExpr) == .degrees(12.5))

        let negExpr = try #require(ModifierSyntaxParser.parseExpression("-90deg"))
        #expect(Angle(syntax: negExpr) == .degrees(-90))

        let plusExpr = try #require(ModifierSyntaxParser.parseExpression("+30deg"))
        #expect(Angle(syntax: plusExpr) == .degrees(30))

        // Reject malformed suffix like `45degrees`
        #expect(ModifierSyntaxParser.parseExpression("45degrees") == nil)

        // End-to-end rotationEffect(45deg) and rotationEffect(-90deg)
        for (style, expected) in [("rotationEffect(45deg)", 45.0), ("rotationEffect(-90deg)", -90.0)] {
            let parsed = parser.parse(style)
            #expect(!parsed.hasIssues, "Unexpected issues for \(style): \(parsed.issues)")
            let rotMod = try #require(parsed.modifiers.first?.viewModifier?.modifier as? RotationEffectModifier)
            guard case .rotationEffect(let angle, _) = rotMod else {
                Issue.record("Expected rotationEffect, got \(rotMod)")
                return
            }
            #expect(approxEqual(angle.degrees, expected, tolerance: 0.0001))
        }
    }

    // MARK: - 4. Security & Regression Guarantees

    @Test("Regression: 32,768 repeated '#' characters still parse in linear time (< 500ms) and raw strings still work")
    func repeatedHashLinearTimeAndRawStrings() throws {
        let parser = makeParser()

        // Linear time on 32,768 '#' characters
        let repeatedHashes = String(repeating: "#", count: 32_768)
        let clock = ContinuousClock()
        let start = clock.now
        let chains = ModifierSyntaxParser.parseChains(from: repeatedHashes)
        let parsed = parser.parse(repeatedHashes)
        let elapsed = start.duration(to: clock.now)

        #expect(elapsed < .milliseconds(500), "Repeated '#' lexing took too long (\(elapsed))")
        #expect(chains.calls.isEmpty)
        #expect(chains.issues.contains { $0.code == "FYRE-MOD-004" })
        #expect(parsed.modifiers.isEmpty)
        #expect(parsed.hasIssues)

        // Raw strings #"..."# and ##"..."## still lex and parse cleanly
        let raw1 = parser.parse(##"navigationTitle(#"Hello "World""#)"##)
        #expect(!raw1.hasIssues, "Unexpected issues for raw string: \(raw1.issues)")
        let navMod1 = try #require(raw1.modifiers.first?.viewModifier?.modifier as? NavigationTitleModifier)
        switch navMod1 {
        case .navigationTitleWithSwiftUICoreText(let resolvedText):
            #expect(resolvedText == SwiftUI.Text(verbatim: #"Hello "World""#))
        case .navigationTitleWithString(let str1):
            #expect(str1 == #"Hello "World""#)
        default:
            Issue.record("Expected navigationTitle text/string, got \(navMod1)")
        }

        let raw2 = parser.parse(###"navigationTitle(##"Hash "# inside"##)"###)
        #expect(!raw2.hasIssues, "Unexpected issues for double-hash raw string: \(raw2.issues)")
        let navMod2 = try #require(raw2.modifiers.first?.viewModifier?.modifier as? NavigationTitleModifier)
        switch navMod2 {
        case .navigationTitleWithSwiftUICoreText(let resolvedText):
            #expect(resolvedText == SwiftUI.Text(verbatim: ##"Hash "# inside"##))
        case .navigationTitleWithString(let str2):
            #expect(str2 == ##"Hash "# inside"##)
        default:
            Issue.record("Expected navigationTitle text/string, got \(navMod2)")
        }

        // Deeply nested attr() enforces maxNestingDepth cleanly without stack overflow
        let deepAttr = String(repeating: "attr(a, ", count: 70) + "1" + String(repeating: ")", count: 70)
        let deepResult = ModifierSyntaxParser.parseChains(from: "padding(\(deepAttr))")
        #expect(deepResult.calls.isEmpty)
        #expect(deepResult.issues.contains { $0.code == "FYRE-MOD-004" })
    }
}

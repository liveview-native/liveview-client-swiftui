import Foundation
import Synchronization
import Testing
@testable import FyreBridge

// MARK: - Test Helpers

private final class VSSRecordingDelegate: FyreHostDelegate, Sendable {
    struct ConsoleEntry: Sendable, Equatable {
        let level: FyreConsoleLevel
        let message: String
    }

    private struct State: Sendable {
        var commits: [RenderCommit] = []
        var navigations: [FyreNavigationEvent] = []
        var consoleEntries: [ConsoleEntry] = []
        var fontFaces: [FyreFontFacePayload] = []
        var failures: [FyreNavigationFailure] = []
    }

    private let state = Mutex(State())

    var commits: [RenderCommit] { state.withLock { $0.commits } }
    var navigations: [FyreNavigationEvent] { state.withLock { $0.navigations } }
    var consoleEntries: [ConsoleEntry] { state.withLock { $0.consoleEntries } }
    var fontFaces: [FyreFontFacePayload] { state.withLock { $0.fontFaces } }
    var failures: [FyreNavigationFailure] { state.withLock { $0.failures } }

    func hostDidEmitCommit(_ commit: RenderCommit) {
        state.withLock { $0.commits.append(commit) }
    }

    func hostDidEmitNavigation(_ event: FyreNavigationEvent) {
        state.withLock { $0.navigations.append(event) }
    }

    func hostDidRequestDialog(_ request: FyreDialogRequest) {}

    func hostDidEmitConsole(level: FyreConsoleLevel, message: String) {
        state.withLock { $0.consoleEntries.append(ConsoleEntry(level: level, message: message)) }
    }

    func hostDidFailNavigation(tabID: FyreTabID, url: URL, errorDescription: String) {
        state.withLock {
            $0.failures.append(FyreNavigationFailure(url: url, message: errorDescription))
        }
    }

    func hostDidFailNavigation(tabID: FyreTabID, failure: FyreNavigationFailure) {
        state.withLock { $0.failures.append(failure) }
    }

    func hostDidDeclareFontFace(_ payload: FyreFontFacePayload) {
        state.withLock { $0.fontFaces.append(payload) }
    }
}

private func parseVML(_ vml: String) throws -> FyreSubtreeNode {
    var nextID: FyreNodeID = 1
    return try LocalVMLParser.parse(vml, startingNodeID: &nextID)
}

private func findSubtree(
    in root: FyreSubtreeNode,
    where predicate: (FyreSubtreeNode) -> Bool
) -> FyreSubtreeNode? {
    var stack: [FyreSubtreeNode] = [root]
    while let node = stack.popLast() {
        if predicate(node) {
            return node
        }
        for child in node.children.reversed() {
            stack.append(child)
        }
    }
    return nil
}

private func findByID(_ explicitID: String, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
    findSubtree(in: root) {
        ($0.kind == .element || $0.kind == .template) && $0.attributes["id"] == explicitID
    }
}

private func findByTag(_ tagName: String, in root: FyreSubtreeNode) -> FyreSubtreeNode? {
    findSubtree(in: root) { $0.kind == .element && $0.tagName == tagName }
}

private func resolveStyles(
    vml: String,
    vss: String,
    baseURL: URL? = URL(string: "https://app.example.com/styles/app.vss"),
    profile: FyreClientProfile = FyreClientProfile(target: .ios, osVersion: "26.0"),
    viewport: FyreViewportMetrics? = FyreViewportMetrics(width: 390, height: 844),
    capabilities: FyreDialectCapabilities? = nil,
    supportsCache: VSSSupportsCache = VSSSupportsCache(),
    importLoader: ((URL) -> VSSImportLoadResult)? = nil
) throws -> (root: FyreSubtreeNode, compiled: VSSCompiledStylesheetSet, result: VSSResolutionResult) {
    let root = try parseVML(vml)
    let compiled = LocalVSSEngine.compile(
        sources: [VSSStylesheetSource(vss: vss, url: baseURL, contentType: "text/swiftui+vss")],
        activeDialect: capabilities?.dialect ?? "swiftui",
        importLoader: importLoader
    )
    let result = LocalVSSEngine.resolve(
        root: root,
        compiled: compiled,
        profile: profile,
        viewport: viewport,
        capabilities: capabilities,
        supportsCache: supportsCache
    )
    return (root, compiled, result)
}

// MARK: - VSS 1.0 Core Engine Test Suite

@Suite("VSS 1.0 Core Parser, Engine & LocalVMLMockHost Tests")
struct VSSEngineTests {

    // MARK: - 1. Lexing, Comments & Resource Bounds (§2.3, §4)

    @Test("Lexing strips UTF-8 BOM and block comments (including unclosed to EOF) while preserving // in URLs and quoted comment markers")
    func lexingBOMCommentsAndURLPreservation() throws {
        let baseURL = try #require(URL(string: "https://app.example.com/styles/main.vss"))
        let source = "\u{FEFF}" + """
        /* Leading comment */
        @import url(https://cdn.example.com/tokens.vss);
        @font-face {
          font-family: "Demo";
          src: url(https://cdn.example.com/demo.ttf) format("truetype");
        }
        /* Mid comment */
        .banner {
          accessibilityLabel("/* keep inside double quotes */");
          accessibilityHint('/* keep inside single quotes */');
          padding(/* inline comment */ 16);
        }
        /* Unclosed trailing comment runs safely to EOF without losing earlier rules
        .ignored-in-comment { opacity(0); }
        """

        let parsed = LocalVSSParser.parse(source, baseURL: baseURL)
        #expect(parsed.diagnostics.isEmpty)
        #expect(parsed.fontFaces.count == 1)
        #expect(parsed.fontFaces[0].descriptor.sourceURL == URL(string: "https://cdn.example.com/demo.ttf"))

        // Verify @import preserved `https://...` unquoted URL without stripping `//`.
        guard case let .importRule(importRule) = parsed.items.first else {
            Issue.record("Expected leading @import item after BOM and comment stripping")
            return
        }
        #expect(importRule.rawURL == "https://cdn.example.com/tokens.vss")
        #expect(importRule.resolvedURL == URL(string: "https://cdn.example.com/tokens.vss"))

        // Verify quoted `/* ... */` survived verbatim and the unclosed trailing comment dropped `.ignored-in-comment`.
        let rules = parsed.items.compactMap { item -> VSSStyleRule? in
            if case let .styleRule(r) = item { return r }
            return nil
        }
        #expect(rules.count == 1)
        #expect(rules[0].statements == [
            .modifier(#"accessibilityLabel("/* keep inside double quotes */")"#),
            .modifier(#"accessibilityHint('/* keep inside single quotes */')"#),
            .modifier("padding(  16)"),
        ])
    }

    @Test("Stylesheet exceeding 512 KB byte budget is rejected with a warning diagnostic")
    func oversizedStylesheetRejected() {
        let baseRule = ".a { padding(8); }\n"
        let repeatCount = (LocalVSSLimits.maxStylesheetBytes / baseRule.utf8.count) + 5
        let oversized = String(repeating: baseRule, count: repeatCount)
        #expect(oversized.utf8.count > LocalVSSLimits.maxStylesheetBytes)

        let parsed = LocalVSSParser.parse(oversized)
        #expect(parsed.items.isEmpty)
        #expect(parsed.fontFaces.isEmpty)
        #expect(parsed.diagnostics.count == 1)
        #expect(parsed.diagnostics[0].severity == .warning)
        #expect(parsed.diagnostics[0].message.contains("\(LocalVSSLimits.maxStylesheetBytes)"))

        // Boundary check: a stylesheet at or under 512,000 bytes parses normally.
        let validSized = ".ok { padding(4); }" + String(repeating: " ", count: 1_000)
        #expect(validSized.utf8.count <= LocalVSSLimits.maxStylesheetBytes)
        let validParsed = LocalVSSParser.parse(validSized)
        #expect(validParsed.diagnostics.isEmpty)
        #expect(validParsed.items.count == 1)
    }

    @Test("Nesting depth exceeding 64 cap is bounded cleanly for nested style rules and nested at-rules")
    func nestingDepthCapEnforced() {
        // 1. Nested style rules exceeding depth 64.
        let deepDepth = LocalVSSLimits.maxNestingDepth + 4
        var nestedStyle = ""
        for i in 0..<deepDepth {
            nestedStyle += ".n\(i) { "
        }
        nestedStyle += "padding(4);"
        for _ in 0..<deepDepth {
            nestedStyle += " }"
        }
        nestedStyle += "\n.after { opacity(1); }"

        let parsedRules = LocalVSSParser.parse(nestedStyle)
        #expect(parsedRules.diagnostics.contains { $0.message.contains("nesting depth") })
        let trailingRuleExists = parsedRules.items.contains { item in
            if case let .styleRule(rule) = item {
                return rule.statements == [.modifier("opacity(1)")]
            }
            return false
        }
        #expect(trailingRuleExists == true)

        // 2. Nested @media blocks exceeding depth 64.
        var nestedMedia = ""
        for _ in 0..<deepDepth {
            nestedMedia += "@media screen { "
        }
        nestedMedia += ".deep { padding(2); }"
        for _ in 0..<deepDepth {
            nestedMedia += " }"
        }
        nestedMedia += "\n.survivor { padding(12); }"

        let parsedMedia = LocalVSSParser.parse(nestedMedia)
        #expect(parsedMedia.diagnostics.contains { $0.message.contains("nesting depth") })
        let survivorExists = parsedMedia.items.contains { item in
            if case let .styleRule(rule) = item {
                return rule.statements == [.modifier("padding(12)")]
            }
            return false
        }
        #expect(survivorExists == true)
    }

    @Test("URL scheme sanitization rejects javascript:, vbscript:, control chars, and remote file: on @import and @font-face")
    func urlSchemeSanitizationOnImportAndFontFace() throws {
        let httpsBase = try #require(URL(string: "https://app.example.com/styles/app.vss"))
        let localFileBase = URL(fileURLWithPath: "/tmp/fyre/styles/app.vss")

        // Direct API checks
        #expect(LocalVSSParser.resolveAndSanitizeURL("javascript:alert(1)", baseURL: httpsBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("JaVa\tScRiPt:alert(1)", baseURL: httpsBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("vbscript:msgbox(1)", baseURL: httpsBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("https://example.com/a\nb.vss", baseURL: httpsBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("file:///etc/passwd", baseURL: httpsBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("file:///etc/passwd", baseURL: nil) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("file://evil.example/share/a.vss", baseURL: localFileBase) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("data:text/vss;base64,LmEge30=", baseURL: httpsBase, allowDataScheme: false) == nil)
        #expect(LocalVSSParser.resolveAndSanitizeURL("data:font/ttf;base64,AAAA", baseURL: httpsBase, allowDataScheme: true) != nil)

        // Local file -> local file allowed; relative HTTPS resolved cleanly
        #expect(LocalVSSParser.resolveAndSanitizeURL("file:///tmp/fyre/styles/tokens.vss", baseURL: localFileBase) == URL(fileURLWithPath: "/tmp/fyre/styles/tokens.vss"))
        #expect(LocalVSSParser.resolveAndSanitizeURL("./tokens.vss", baseURL: httpsBase) == URL(string: "https://app.example.com/styles/tokens.vss"))
        #expect(LocalVSSParser.resolveAndSanitizeURL("../shared/base.vss", baseURL: httpsBase) == URL(string: "https://app.example.com/shared/base.vss"))

        // End-to-end @import and @font-face rejection
        let vss = """
        @import url("javascript:alert(1)");
        @import url("vbscript:msgbox(1)");
        @import url("file:///etc/passwd");
        @import url("data:text/vss;base64,LmEge30=");
        @font-face {
          font-family: "EvilJS";
          src: url("javascript:alert(1)");
        }
        @font-face {
          font-family: "EvilVB";
          src: url("vbscript:evil()");
        }
        @font-face {
          font-family: "RemoteFile";
          src: url("file:///etc/passwd");
        }
        @font-face {
          font-family: "SafeFont";
          src: url("javascript:bad()"), url("../fonts/Safe.ttf") format("truetype");
        }
        """

        let parsed = LocalVSSParser.parse(vss, baseURL: httpsBase)
        let importItems = parsed.items.compactMap { item -> VSSImportRule? in
            if case let .importRule(imp) = item { return imp }
            return nil
        }
        #expect(importItems.isEmpty)
        #expect(parsed.fontFaces.count == 1)
        #expect(parsed.fontFaces[0].descriptor.family == "SafeFont")
        #expect(parsed.fontFaces[0].descriptor.sourceURL == URL(string: "https://app.example.com/fonts/Safe.ttf"))
        #expect(parsed.diagnostics.count >= 7)
    }

    // MARK: - 2. Selectors & Exact Case Sensitivity (§5)

    @Test("Exact case-sensitive tag, class, ID, universal, and inert-subtree exclusion")
    func caseSensitiveTagClassIDAndUniversal() throws {
        let vml = """
        <vml>
          <head>
            <meta name="x" content="y"/>
            <style>.unused { opacity(0); }</style>
          </head>
          <body>
            <VStack id="Main" class="Card Primary">
              <vstack id="main" class="card">
                <Text id="leaf">Hello</Text>
              </vstack>
              <template id="tpl">
                <VStack id="InsideTpl" class="Card"/>
              </template>
            </VStack>
          </body>
        </vml>
        """
        let vss = """
        * { tag("star"); }
        VStack { tag("VStack-upper"); }
        vstack { tag("vstack-lower"); }
        .Card { tag("Card-upper"); }
        .card { tag("card-lower"); }
        #Main { tag("Main-upper"); }
        #main { tag("main-lower"); }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID

        let mainStack = try #require(findByID("Main", in: root))
        let lowerStack = try #require(findByID("main", in: root))
        let leaf = try #require(findByID("leaf", in: root))
        let meta = try #require(findByTag("meta", in: root))
        let tpl = try #require(findByID("tpl", in: root))
        let insideTpl = try #require(findByID("InsideTpl", in: root))

        // Ascending specificity: * (0,0,0) < VStack (0,0,1) < .Card (0,1,0) < #Main (1,0,0)
        #expect(map[mainStack.id] == [
            #"tag("star")"#,
            #"tag("VStack-upper")"#,
            #"tag("Card-upper")"#,
            #"tag("Main-upper")"#,
        ])
        #expect(map[lowerStack.id] == [
            #"tag("star")"#,
            #"tag("vstack-lower")"#,
            #"tag("card-lower")"#,
            #"tag("main-lower")"#,
        ])
        #expect(map[leaf.id] == [#"tag("star")"#])

        // Metadata and <template> subtrees are inert and resolve to nil.
        #expect(map[meta.id] == .some(nil))
        #expect(map[tpl.id] == .some(nil))
        #expect(map[insideTpl.id] == .some(nil))
    }

    @Test("All 6 attribute operators (=, ~=, |=, ^=, $=, *=), existence check, case flags i/s, and case-sensitive attribute names")
    func attributeSelectorsAndCaseFlags() throws {
        let vml = """
        <VStack>
          <Text id="t1"
                disabled=""
                role="Destructive"
                tags="alpha Active beta"
                lang="en-US"
                dataTier="pro-max"
                href="/docs/Report.PDF"
                title="Big SALE Today"/>
          <Text id="t2"
                role="normal"
                tags="alpha beta"
                lang="english"
                datatier="pro-max"
                href="/docs/report.txt"
                title="Regular price"/>
        </VStack>
        """
        let vss = """
        [disabled] { m("exists"); }
        [role="Destructive"] { m("eq-exact"); }
        [role="destructive"] { m("eq-wrong-case"); }
        [role="destructive" i] { m("eq-i"); }
        [role="destructive" s] { m("eq-s-miss"); }
        [tags~="Active"] { m("includes-exact"); }
        [tags~="active" i] { m("includes-i"); }
        [lang|="en"] { m("dash-match"); }
        [dataTier^="pro"] { m("prefix-exact"); }
        [dataTier^="PRO" i] { m("prefix-i"); }
        [href$=".PDF"] { m("suffix-exact"); }
        [href$=".pdf" i] { m("suffix-i"); }
        [href$=".pdf" s] { m("suffix-s-miss"); }
        [title*="SALE"] { m("sub-exact"); }
        [title*="sale" i] { m("sub-i"); }
        [title*="sale" s] { m("sub-s-miss"); }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID
        let t1 = try #require(findByID("t1", in: root))
        let t2 = try #require(findByID("t2", in: root))

        #expect(map[t1.id] == [
            #"m("exists")"#,
            #"m("eq-exact")"#,
            #"m("eq-i")"#,
            #"m("includes-exact")"#,
            #"m("includes-i")"#,
            #"m("dash-match")"#,
            #"m("prefix-exact")"#,
            #"m("prefix-i")"#,
            #"m("suffix-exact")"#,
            #"m("suffix-i")"#,
            #"m("sub-exact")"#,
            #"m("sub-i")"#,
        ])
        // t2 has `datatier` (wrong attr name case), `lang="english"` (not en or en-*), etc. -> zero matches!
        #expect(map[t2.id] == [])
    }

    @Test("All 4 combinators (descendant, child, next-sibling, subsequent-sibling)")
    func allFourCombinators() throws {
        let vml = """
        <VStack id="outer">
          <HStack id="row">
            <Text id="lead">A</Text>
            <Button id="adj">B</Button>
            <Text id="mid">C</Text>
            <Button id="later">D</Button>
          </HStack>
        </VStack>
        """
        let vss = """
        #outer Button { m("desc"); }
        #outer > Button { m("direct-outer-miss"); }
        #row > Button { m("child"); }
        Text + Button { m("next-sib"); }
        #lead + Button { m("lead-next"); }
        #lead ~ Button { m("lead-subseq"); }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID
        let adj = try #require(findByID("adj", in: root))
        let later = try #require(findByID("later", in: root))

        // Note specificity ordering:
        // Text + Button = (0,0,2)
        // #outer Button = (1,0,1), #row > Button = (1,0,1), #lead + Button = (1,0,1), #lead ~ Button = (1,0,1)
        #expect(map[adj.id] == [
            #"m("next-sib")"#,
            #"m("desc")"#,
            #"m("child")"#,
            #"m("lead-next")"#,
            #"m("lead-subseq")"#,
        ])
        #expect(map[later.id] == [
            #"m("next-sib")"#,
            #"m("desc")"#,
            #"m("child")"#,
            #"m("lead-subseq")"#,
        ])
    }

    @Test("Logical pseudo-classes :is(), :where() (zero specificity), :not(), and :has() with relative selectors")
    func logicalPseudoClassesAndSpecificity() throws {
        let vml = """
        <VStack id="rootBox">
          <HStack id="cardWithIcon" class="card">
            <Image id="icon" class="icon" systemName="star"/>
            <Text id="title" class="title">Featured</Text>
          </HStack>
          <HStack id="plainCard" class="card muted">
            <Text id="sub">Plain</Text>
          </HStack>
          <Button id="afterCard">Go</Button>
        </VStack>
        """
        let vss = """
        /* :where(#cardWithIcon) has (0,0,0) specificity so plain `HStack` (0,0,1) MUST come AFTER it! */
        :where(#cardWithIcon, :invalid-bogus-selector) { m("where-zero"); }
        HStack { m("type-one"); }
        /* :is(#cardWithIcon, .muted) has max specificity (1,0,0) */
        :is(#cardWithIcon, .muted) { m("is-high"); }
        .card:not(.muted) { m("not-muted"); }
        .card:has(> Image.icon) { m("has-child-icon"); }
        .card:has(+ Button) { m("has-next-btn"); }
        .card:has(~ Button) { m("has-subseq-btn"); }
        #rootBox:has(Image.icon) { m("has-desc-icon"); }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID
        let rootBox = try #require(findByID("rootBox", in: root))
        let cardWithIcon = try #require(findByID("cardWithIcon", in: root))
        let plainCard = try #require(findByID("plainCard", in: root))

        #expect(map[rootBox.id] == [#"m("has-desc-icon")"#])

        // cardWithIcon matches:
        // - :where(...) -> (0,0,0)
        // - HStack -> (0,0,1)
        // - .card:has(+ Button) -> does NOT match (next sibling is plainCard)
        // - .card:has(~ Button) -> (0,1,1)
        // - .card:not(.muted) -> (0,2,0)
        // - .card:has(> Image.icon) -> (0,2,1)
        // - :is(#cardWithIcon, .muted) -> (1,0,0)
        #expect(map[cardWithIcon.id] == [
            #"m("where-zero")"#,
            #"m("type-one")"#,
            #"m("has-subseq-btn")"#,
            #"m("not-muted")"#,
            #"m("has-child-icon")"#,
            #"m("is-high")"#,
        ])

        // plainCard matches:
        // - HStack (0,0,1)
        // - .card:has(+ Button) (0,1,1)
        // - .card:has(~ Button) (0,1,1)
        // - :is(#cardWithIcon, .muted) -> (1,0,0)
        #expect(map[plainCard.id] == [
            #"m("type-one")"#,
            #"m("has-next-btn")"#,
            #"m("has-subseq-btn")"#,
            #"m("is-high")"#,
        ])
    }

    @Test("Structural pseudo-classes :root, :first-child, :last-child, :only-child, :nth-child, :nth-last-child, :empty, and ::slot()")
    func structuralPseudoClassesAndSlot() throws {
        let vml = """
        <VStack id="rootStack">
          <Section id="sec">
            <Text id="hdr" template="header">Header</Text>
            <Text id="c1" class="item">1</Text>
            <Text id="c2" class="item">2</Text>
            <Text id="c3" class="item">3</Text>
            <Text id="c4">4</Text>
          </Section>
          <HStack id="soloWrap">
            <Circle id="solo"><!-- comment only still empty --></Circle>
          </HStack>
        </VStack>
        """
        let vss = """
        :root { m("root"); }
        Section > :first-child { m("first"); }
        Section > :last-child { m("last"); }
        Section > :nth-child(2n+1) { m("odd-formula"); }
        Section > :nth-child(even) { m("even"); }
        Section > :nth-child(odd) { m("odd-kw"); }
        Section > :nth-last-child(2) { m("second-from-end"); }
        Section > :nth-child(2 of .item) { m("second-item"); }
        Section::slot(header) { m("slot-header"); }
        :only-child { m("only"); }
        Circle:empty { m("empty-circle"); }
        Text:empty { m("empty-text-miss"); }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID

        let rootStack = try #require(findByID("rootStack", in: root))
        let hdr = try #require(findByID("hdr", in: root))
        let c1 = try #require(findByID("c1", in: root))
        let c2 = try #require(findByID("c2", in: root))
        let c3 = try #require(findByID("c3", in: root))
        let c4 = try #require(findByID("c4", in: root))
        let solo = try #require(findByID("solo", in: root))

        #expect(map[rootStack.id] == [#"m("root")"#])

        // hdr is 1st child of Section AND matches Section::slot(header) (spec (0,0,2))
        let hdrMods = try #require(map[hdr.id] ?? nil)
        #expect(hdrMods.contains(#"m("slot-header")"#))
        #expect(hdrMods.contains(#"m("first")"#))
        #expect(hdrMods.contains(#"m("odd-formula")"#))
        #expect(hdrMods.contains(#"m("odd-kw")"#))

        // c1 is child #2 (even), 1st .item
        #expect(map[c1.id] == [#"m("even")"#])

        // c2 is child #3 (odd), 2nd .item
        #expect(map[c2.id] == [
            #"m("odd-formula")"#,
            #"m("odd-kw")"#,
            #"m("second-item")"#,
        ])

        // c3 is child #4 (even) and 2nd from end (out of 5 children: hdr, c1, c2, c3, c4)
        #expect(map[c3.id] == [
            #"m("even")"#,
            #"m("second-from-end")"#,
        ])

        // c4 is child #5 (last, odd)
        #expect(map[c4.id] == [
            #"m("last")"#,
            #"m("odd-formula")"#,
            #"m("odd-kw")"#,
        ])

        // solo is only child and empty (comment does not break :empty)
        #expect(map[solo.id] == [
            #"m("only")"#,
            #"m("empty-circle")"#,
        ])
    }

    @Test("Interactive & state pseudo-classes (:hover, :active, :focus, :focus-visible, :focus-within, :disabled, :enabled, :checked, :invalid, :placeholder-shown)")
    func interactiveAndStatePseudoClasses() throws {
        // Construct tree with explicit interactionStates and controlStates.
        let focusedField = FyreSubtreeNode(
            id: 3,
            kind: .element,
            tagName: "TextField",
            attributes: ["id": "input", "placeholder": "Email", "required": "true"],
            controlState: .text(value: ""),
            interactionStates: [.focus, .focusVisible]
        )
        let activeHoveredBtn = FyreSubtreeNode(
            id: 4,
            kind: .element,
            tagName: "Button",
            attributes: ["id": "btn"],
            interactionStates: [.hover, .active]
        )
        let disabledBtn = FyreSubtreeNode(
            id: 5,
            kind: .element,
            tagName: "Button",
            attributes: ["id": "disBtn", "disabled": "true"],
            interactionStates: [.disabled]
        )
        let checkedToggle = FyreSubtreeNode(
            id: 6,
            kind: .element,
            tagName: "Toggle",
            attributes: ["id": "tog", "isOn": "true"],
            controlState: .checked(true),
            interactionStates: [.checked]
        )
        let filledField = FyreSubtreeNode(
            id: 7,
            kind: .element,
            tagName: "TextField",
            attributes: ["id": "filled", "placeholder": "Name"],
            controlState: .text(value: "Ada")
        )
        let formGroup = FyreSubtreeNode(
            id: 2,
            kind: .element,
            tagName: "VStack",
            attributes: ["id": "form"],
            children: [focusedField, activeHoveredBtn, disabledBtn, checkedToggle, filledField]
        )
        let doc = FyreSubtreeNode(id: 1, kind: .document, children: [formGroup])

        let vss = """
        VStack:focus-within { m("focus-within"); }
        TextField:focus { m("focus"); }
        TextField:focus-visible { m("focus-visible"); }
        TextField:invalid { m("invalid"); }
        TextField:placeholder-shown { m("placeholder-shown"); }
        Button:hover { m("hover"); }
        Button:active { m("active"); }
        Button:disabled { m("disabled"); }
        Button:enabled { m("enabled"); }
        Toggle:checked { m("checked"); }
        """

        let compiled = LocalVSSEngine.compile(sources: [VSSStylesheetSource(vss: vss)])
        let res = LocalVSSEngine.resolve(
            root: doc,
            compiled: compiled,
            profile: FyreClientProfile(target: .macos, osVersion: "26.0")
        )
        let map = res.statementsByNodeID

        #expect(map[2] == [#"m("focus-within")"#])
        #expect(map[3] == [
            #"m("focus")"#,
            #"m("focus-visible")"#,
            #"m("invalid")"#,
            #"m("placeholder-shown")"#,
        ])
        #expect(map[4] == [
            #"m("hover")"#,
            #"m("active")"#,
            #"m("enabled")"#,
        ])
        #expect(map[5] == [#"m("disabled")"#])
        #expect(map[6] == [#"m("checked")"#])
        #expect(map[7] == [])
    }

    @Test("Exact CSS Selectors Level 4 specificity (A, B, C) calculation and sorting")
    func specificityCalculationAndSorting() throws {
        func spec(_ selector: String) throws -> VSSSpecificity {
            let list = try #require(LocalVSSParser.parseSelectorList(selector))
            return try #require(list.first).specificity
        }

        #expect(try spec("*") == VSSSpecificity(a: 0, b: 0, c: 0))
        #expect(try spec(":where(#Main.card[role='x'])") == VSSSpecificity(a: 0, b: 0, c: 0))
        #expect(try spec("VStack") == VSSSpecificity(a: 0, b: 0, c: 1))
        #expect(try spec("Section::slot(header)") == VSSSpecificity(a: 0, b: 0, c: 2))
        #expect(try spec(".card") == VSSSpecificity(a: 0, b: 1, c: 0))
        #expect(try spec("Button.primary[role='cta']:hover") == VSSSpecificity(a: 0, b: 3, c: 1))
        #expect(try spec("#Main") == VSSSpecificity(a: 1, b: 0, c: 0))
        #expect(try spec(":is(#Main, .card)") == VSSSpecificity(a: 1, b: 0, c: 0))
        #expect(try spec(":not(.muted, #special)") == VSSSpecificity(a: 1, b: 0, c: 0))
        #expect(try spec(":nth-child(2n of .item.active)") == VSSSpecificity(a: 0, b: 3, c: 0))

        // Verify strict cascade sorting by specificity regardless of source order.
        let vml = #"<Text id="hero" class="a b">Title</Text>"#
        let vss = """
        #hero { m("id"); }
        .a.b { m("two-class"); }
        .a { m("one-class"); }
        Text { m("type"); }
        * { m("univ"); }
        """
        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let hero = try #require(findByID("hero", in: root))
        #expect(res.statementsByNodeID[hero.id] == [
            #"m("univ")"#,
            #"m("type")"#,
            #"m("one-class")"#,
            #"m("two-class")"#,
            #"m("id")"#,
        ])
    }

    // MARK: - 3. Rule Bodies, Brace Disambiguation & CSS Nesting (§6, §10, §13)

    @Test("Rule body §6.1 brace disambiguation keeps {...} inside (...)/[...] in modifier statement while statement-level { opens nested rule")
    func ruleBodyBraceDisambiguationAndNesting() throws {
        let vml = """
        <VStack id="card" class="card">
          <Text id="title" class="title">Card Title</Text>
          <Text id="body">Body</Text>
        </VStack>
        """
        let vss = """
        .card {
          --card-bg: #ffffff;
          customData({alpha: 1, nested: [2, {beta: 3}]});
          tag([{key: "v"}]);

          &:hover {
            scaleEffect(1.02);
          }

          & > Text.title {
            font(.headline);
            bold();
          }

          Text {
            opacity(0.95);
          }

          @media (prefers-color-scheme: dark) {
            --card-bg: #1e293b;
            background(var(--card-bg));
          }

          @supports (padding()) {
            padding(12);
          }
        }
        """

        let caps = FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: ["VStack", "Text"],
            supportedModifiers: ["padding"]
        )
        let darkProfile = FyreClientProfile(target: .macos, osVersion: "26.0", colorScheme: .dark)
        let (root, compiled, res) = try resolveStyles(
            vml: vml,
            vss: vss,
            profile: darkProfile,
            capabilities: caps
        )
        #expect(compiled.diagnostics.isEmpty)

        let card = try #require(findByID("card", in: root))
        let title = try #require(findByID("title", in: root))
        let body = try #require(findByID("body", in: root))

        #expect(res.statementsByNodeID[card.id] == [
            "customData({alpha: 1, nested: [2, {beta: 3}]})",
            #"tag([{key: "v"}])"#,
            "background(#1e293b)",
            "padding(12)",
        ])
        // Nested `& > Text.title` has specificity (0,2,1), nested implicit `Text` has (0,1,1).
        #expect(res.statementsByNodeID[title.id] == [
            "opacity(0.95)",
            "font(.headline)",
            "bold()",
        ])
        #expect(res.statementsByNodeID[body.id] == [
            "opacity(0.95)",
        ])

        // Verify nested `&:hover` triggers when card has `.hover` interaction state.
        let hoveredCard = FyreSubtreeNode(
            id: 10,
            kind: .element,
            tagName: "VStack",
            attributes: ["class": "card"],
            interactionStates: [.hover]
        )
        let hoveredDoc = FyreSubtreeNode(id: 1, kind: .document, children: [hoveredCard])
        let hoveredRes = LocalVSSEngine.resolve(
            root: hoveredDoc,
            compiled: compiled,
            profile: darkProfile,
            capabilities: caps
        )
        let hoveredMods = try #require(hoveredRes.statementsByNodeID[10] ?? nil)
        #expect(hoveredMods.contains("scaleEffect(1.02)"))
    }

    @Test("Error recovery skips invalid selectors, unbalanced statements, and unknown @at-rules without aborting valid rules (§13)")
    func errorRecoveryPreservesValidSubsequentRules() throws {
        let vml = #"<VStack id="box" class="ok"><Text id="t">Hi</Text></VStack>"#
        let vss = """
        @unknown-statement foo bar;
        @keyframes pulse {
          0% { opacity(0); }
          100% { opacity(1); }
        }
        [unclosed-selector { padding(999); }
        VStack >> Text { opacity(0); }
        .unclosed {
          padding((16);
        }
        .ok {
          padding(16));
          padding(12);
          background(.blue);
        }
        Text {
          font(.body);
        }
        """

        let (root, compiled, res) = try resolveStyles(vml: vml, vss: vss)
        #expect(compiled.diagnostics.count >= 4)

        let box = try #require(findByID("box", in: root))
        let text = try #require(findByID("t", in: root))
        // Unbalanced `padding(16));` was skipped, while `padding(12);` and `background(.blue);` applied!
        #expect(res.statementsByNodeID[box.id] == ["padding(12)", "background(.blue)"])
        #expect(res.statementsByNodeID[text.id] == ["font(.body)"])
    }

    // MARK: - 4. Two-Phase Cascade, var(), attr(), reset;, & Unified Inline Folding (§7, §8)

    @Test("Two-phase cascade inherits --* tokens and overrides .card.compact without duplicating padding()")
    func twoPhaseCascadeInheritanceAndCardCompactPattern() throws {
        let vml = """
        <vml>
          <body>
            <VStack id="normal" class="card">
              <Text id="childText" class="label">Inside Normal</Text>
            </VStack>
            <VStack id="compact" class="card compact">
              <Text id="compactChild" class="label">Inside Compact</Text>
            </VStack>
          </body>
        </vml>
        """
        let vss = """
        :root {
          --card-pad: 16;
          --card-bg: #ffffff;
          --card-radius: 14;
          --ink: #0f172a;
        }
        .card {
          padding(var(--card-pad, 16));
          background(var(--card-bg, .background), in: .rect(cornerRadius: var(--card-radius, 14)));
        }
        .card.compact {
          --card-pad: 8;
          --card-radius: 10;
          --ink: #334155;
        }
        .label {
          foregroundStyle(var(--ink));
        }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let map = res.statementsByNodeID

        let normal = try #require(findByID("normal", in: root))
        let compact = try #require(findByID("compact", in: root))
        let childText = try #require(findByID("childText", in: root))
        let compactChild = try #require(findByID("compactChild", in: root))

        #expect(map[normal.id] == [
            "padding(16)",
            "background(#ffffff, in: .rect(cornerRadius: 14))",
        ])
        // Exactly ONE padding(8) and ONE background with cornerRadius 10!
        #expect(map[compact.id] == [
            "padding(8)",
            "background(#ffffff, in: .rect(cornerRadius: 10))",
        ])
        // Inherited --ink respects parent override.
        #expect(map[childText.id] == ["foregroundStyle(#0f172a)"])
        #expect(map[compactChild.id] == ["foregroundStyle(#334155)"])
    }

    @Test("var() fallbacks, nested fallbacks, missing-without-fallback skipping, cycle detection, depth-32 cap, and billion-laughs 4096-byte cap")
    func varSubstitutionEdgeCasesAndSecurityCaps() throws {
        // 1. Fallbacks, nested fallbacks, case-sensitivity, missing-without-fallback, and cycles.
        let vml = #"<VStack id="box"/>"#
        let vss = """
        :root {
          --defined: 20;
          --Defined: 99;
          --b: 14;
          --cyc1: var(--cyc2);
          --cyc2: var(--cyc1);
        }
        #box {
          padding(var(--defined));
          cornerRadius(var(--Defined));
          opacity(var(--missing, 0.5));
          spacing(var(--missingA, var(--b, 12)));
          shadow(radius: var(--missingA, var(--missingB, 6)));
          frame(width: var(--undefinedNoFallback));
          background(var(--cyc1));
          tint(var(--cyc1, .blue));
          scaleEffect(1.0);
        }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let box = try #require(findByID("box", in: root))
        #expect(res.statementsByNodeID[box.id] == [
            "padding(20)",
            "cornerRadius(99)",
            "opacity(0.5)",
            "spacing(14)",
            "shadow(radius: 6)",
            "tint(.blue)",
            "scaleEffect(1.0)",
        ])
        // Missing without fallback + cyclic without fallback each emit a warning diagnostic.
        #expect(res.diagnostics.count == 2)
        #expect(res.diagnostics.contains { $0.message.contains("--undefinedNoFallback") })
        #expect(res.diagnostics.contains { $0.message.contains("cyclic") || $0.message.contains("--cyc1") })

        // 2. Depth-32 cap (`LocalVSSLimits.maxVarExpansionDepth == 32`).
        var chainDecls = ""
        for i in 0..<35 {
            chainDecls += "--d\(i): var(--d\(i + 1));\n"
        }
        chainDecls += "--d35: 12;\n"
        let depthVSS = """
        :root { \(chainDecls) }
        #box {
          padding(var(--d0));
          opacity(0.8);
        }
        """
        let (depthRoot, _, depthRes) = try resolveStyles(vml: vml, vss: depthVSS)
        let depthBox = try #require(findByID("box", in: depthRoot))
        #expect(depthRes.statementsByNodeID[depthBox.id] == ["opacity(0.8)"])
        #expect(depthRes.diagnostics.contains { $0.message.contains("depth") })

        // 3. Billion-laughs exponential expansion capped at 4,096 bytes.
        let bombVSS = """
        :root {
          --l0: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
          --l1: var(--l0) var(--l0);
          --l2: var(--l1) var(--l1);
          --l3: var(--l2) var(--l2);
          --l4: var(--l3) var(--l3);
          --l5: var(--l4) var(--l4);
          --l6: var(--l5) var(--l5);
          --l7: var(--l6) var(--l6);
          --l8: var(--l7) var(--l7);
          --l9: var(--l8) var(--l8);
        }
        #box {
          accessibilityLabel(var(--l9));
          padding(4);
        }
        """
        let (bombRoot, _, bombRes) = try resolveStyles(vml: vml, vss: bombVSS)
        let bombBox = try #require(findByID("box", in: bombRoot))
        #expect(bombRes.statementsByNodeID[bombBox.id] == ["padding(4)"])
        #expect(bombRes.diagnostics.contains { $0.message.contains("\(LocalVSSLimits.maxVarExpandedBytes)") })
    }

    @Test("Crane-side attr() resolves all 10 types, validates invalid values, handles fallbacks, and skips only affected statements")
    func attrSubstitutionAllTypesAndValidation() throws {
        let vml = """
        <VStack id="ok"
                data-str='Hi "Bob"'
                data-num="-12.5"
                data-int="42"
                data-len="16px"
                data-color="#2563eb"
                data-dotcolor=".blue.opacity(0.5)"
                data-angle="45deg"
                data-url="https://cdn.example.com/bg.png"
                data-bool="TRUE"
                data-ident="headline"
                data-any="custom(1, [2])"
                dataCase="99"/>
        """
        let vss = """
        :root { --fallback-color: #ef4444; }
        #ok {
          label(attr(data-str));
          strTyped(attr(data-str type(<string>)));
          num(attr(data-num type(<number>)));
          intVal(attr(data-int type(<integer>)));
          len(attr(data-len type(<length>)));
          fg(attr(data-color type(<color>)));
          fgDot(attr(data-dotcolor type(<color>)));
          rot(attr(data-angle type(<angle>)));
          img(attr(data-url type(<url>)));
          flag(attr(data-bool type(<boolean>)));
          idTok(attr(data-ident type(<ident>)));
          rawTok(attr(data-any type(*)));
          caseHit(attr(dataCase type(<integer>)));
          caseMissFallback(attr(datacase type(<integer>), 7));
          invalidTypeFallback(attr(data-str type(<number>), 10));
          missingFallbackVar(attr(data-missing type(<color>), var(--fallback-color)));
          missingNoFallback(attr(data-nope type(<number>)));
          invalidNoFallback(attr(data-num type(<integer>)));
          unsafeURLNoFallback(attr(data-str type(<url>)));
          survivor();
        }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let ok = try #require(findByID("ok", in: root))

        #expect(res.statementsByNodeID[ok.id] == [
            #"label("Hi \"Bob\"")"# ,
            #"strTyped("Hi \"Bob\"")"# ,
            "num(-12.5)",
            "intVal(42)",
            "len(16px)",
            "fg(#2563eb)",
            "fgDot(.blue.opacity(0.5))",
            "rot(45deg)",
            #"img(url("https://cdn.example.com/bg.png"))"#,
            "flag(true)",
            "idTok(headline)",
            "rawTok(custom(1, [2]))",
            "caseHit(99)",
            "caseMissFallback(7)",
            "invalidTypeFallback(10)",
            "missingFallbackVar(#ef4444)",
            "survivor()",
        ])
        // The 3 invalid/missing statements without fallback produced 3 diagnostics without dropping survivor().
        #expect(res.diagnostics.count == 3)

        // Verify injection rejection for type(*) (semicolon / unbalanced parens) and type(<url>) (`javascript:`).
        let injectionVML = #"<VStack id="evil" bad-any="a(); b()" bad-url="javascript:alert(1)" bad-color="notacolor" bad-angle="45px" bad-len="12bogus" bad-bool="maybe" bad-ident="two words"/>"#
        let injectionVSS = """
        #evil {
          m1(attr(bad-any type(*), safe1));
          m2(attr(bad-url type(<url>), safe2));
          m3(attr(bad-color type(<color>), safe3));
          m4(attr(bad-angle type(<angle>), safe4));
          m5(attr(bad-len type(<length>), safe5));
          m6(attr(bad-bool type(<boolean>), safe6));
          m7(attr(bad-ident type(<ident>), safe7));
        }
        """
        let (evilRoot, _, evilRes) = try resolveStyles(vml: injectionVML, vss: injectionVSS)
        let evil = try #require(findByID("evil", in: evilRoot))
        #expect(evilRes.statementsByNodeID[evil.id] == [
            "m1(safe1)", "m2(safe2)", "m3(safe3)", "m4(safe4)", "m5(safe5)", "m6(safe6)", "m7(safe7)",
        ])
    }

    @Test("reset; clears lower-cascade modifiers without clearing --* custom properties, and inline style folds at highest priority even with zero stylesheets")
    func resetAndUnifiedInlineFolding() async throws {
        // 1. reset; clears modifiers while preserving --* custom properties, and inline --* overrides Phase 1!
        let vml = """
        <VStack id="wrap">
          <Button id="btn" class="unstyled" style="--accent: #10b981; opacity(0.95);">Save</Button>
          <Button id="inlineReset" style="reset; buttonStyle(.bordered);">Inline Reset</Button>
        </VStack>
        """
        let vss = """
        @layer base, utilities;
        @layer base {
          :root { --accent: #2563eb; }
          Button {
            padding(12);
            background(.gray);
          }
        }
        @layer utilities {
          .unstyled {
            reset;
            buttonStyle(.plain);
            tint(var(--accent));
          }
        }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let btn = try #require(findByID("btn", in: root))
        let inlineReset = try #require(findByID("inlineReset", in: root))

        // `reset;` cleared padding(12) & background(.gray), preserved --accent overridden by inline `#10b981`,
        // and inline `opacity(0.95)` folded last!
        #expect(res.statementsByNodeID[btn.id] == [
            "buttonStyle(.plain)",
            "tint(#10b981)",
            "opacity(0.95)",
        ])
        // Inline `reset;` cleared base `Button` modifiers and left only `buttonStyle(.bordered)`.
        #expect(res.statementsByNodeID[inlineReset.id] == [
            "buttonStyle(.bordered)",
        ])

        // 2. Document with ZERO <link> and ZERO <style> still activates VSS when inline style uses --*, var(), or reset;
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())

        let zeroSheetVML = """
        <VStack id="parent" style="--pad: 14; padding(var(--pad));">
          <Text id="child" style="padding(var(--pad)); opacity(0.9);">No Stylesheet</Text>
          <Button id="resetOnly" style="padding(4); reset; buttonStyle(.plain);">Reset Only</Button>
        </VStack>
        """
        let commit = try #require(host.loadVML(zeroSheetVML, into: tabID))
        guard case let .resetDocument(loadedRoot) = commit.ops.first else {
            Issue.record("Expected resetDocument op")
            return
        }
        let parentNode = try #require(findByID("parent", in: loadedRoot))
        let childNode = try #require(findByID("child", in: loadedRoot))
        let resetOnlyNode = try #require(findByID("resetOnly", in: loadedRoot))

        #expect(parentNode.resolvedStyleStatements == ["padding(14)"])
        #expect(childNode.resolvedStyleStatements == ["padding(14)", "opacity(0.9)"])
        #expect(resetOnlyNode.resolvedStyleStatements == ["buttonStyle(.plain)"])
    }

    // MARK: - 5. At-Rules (@layer, @import, @media, @supports, @font-face) (§9)

    @Test("@layer order statement, nested sublayers, anonymous layers, and unlayered priority (CSS Cascade 5)")
    func cascadeLayersHierarchyAndUnlayeredPriority() throws {
        let vml = #"<Button id="b" class="btn util">Click</Button>"#
        let vss = """
        @layer tokens, base, components, utilities;

        /* Unlayered appears FIRST in source yet MUST rank HIGHEST in cascade! */
        Button { m("unlayered-first-in-source"); }

        @layer utilities {
          .util { m("utilities"); }
        }

        @layer {
          .btn { m("anon-after-declared"); }
        }

        @layer components {
          .btn { m("components-parent"); }
          @layer buttons {
            #b { m("components.buttons-nested"); }
          }
        }

        @layer components.buttons {
          .btn { m("components.buttons-dotted"); }
        }

        @layer base {
          #b { m("base-id"); }
        }
        """

        let (root, _, res) = try resolveStyles(vml: vml, vss: vss)
        let b = try #require(findByID("b", in: root))

        // CSS Cascade 5 layer ordering (lowest -> highest):
        // base < components.buttons < components < utilities < anonymous < unlayered
        // Inside components.buttons: .btn (0,1,0) < #b (1,0,0)
        #expect(res.statementsByNodeID[b.id] == [
            #"m("base-id")"#,
            #"m("components.buttons-dotted")"#,
            #"m("components.buttons-nested")"#,
            #"m("components-parent")"#,
            #"m("utilities")"#,
            #"m("anon-after-declared")"#,
            #"m("unlayered-first-in-source")"#,
        ])
    }

    @Test("@import with layer(...), supports(...), media query, relative URL resolution, depth cap 8, cycle breaking, and late-@import rejection (§9.5)")
    func importRulesDepthCapCycleBreakingAndLateRejection() throws {
        let mainURL = try #require(URL(string: "https://app.example.com/styles/main.vss"))
        let tokensURL = try #require(URL(string: "https://app.example.com/styles/tokens.vss"))
        let darkButtonsURL = try #require(URL(string: "https://app.example.com/shared/dark-buttons.vss"))
        let lateURL = try #require(URL(string: "https://app.example.com/styles/late.vss"))

        let sheets: [URL: String] = [
            tokensURL: """
            :root { --accent: #38bdf8; }
            .btn { m("from-tokens"); }
            """,
            darkButtonsURL: """
            .btn { m("from-dark-supported"); tint(var(--accent)); }
            """,
            lateURL: """
            .btn { m("from-late-MUST-NOT-APPLY"); }
            """,
        ]

        let mainVSS = """
        @charset "utf-8";
        @layer tokens, components, utilities;
        @import url("./tokens.vss") layer(tokens);
        @import "../shared/dark-buttons.vss" layer(components.buttons) supports(padding()) (prefers-color-scheme: dark);
        @layer utilities {
          .btn { m("from-utilities"); }
        }
        @import url("./late.vss");
        """

        let caps = FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: ["Button"],
            supportedModifiers: ["padding"]
        )
        let vml = #"<Button id="btn" class="btn">Go</Button>"#

        let (darkRoot, darkCompiled, darkRes) = try resolveStyles(
            vml: vml,
            vss: mainVSS,
            baseURL: mainURL,
            profile: FyreClientProfile(target: .ios, osVersion: "26.0", colorScheme: .dark),
            capabilities: caps
        ) { url in
            if let src = sheets[url] {
                return .loaded(vss: src, contentType: "text/swiftui+vss")
            }
            return .notFound
        }

        // Late @import after rules emitted a diagnostic and did NOT apply.
        #expect(darkCompiled.diagnostics.contains { $0.message.contains("@import must precede") })
        let darkBtn = try #require(findByID("btn", in: darkRoot))
        #expect(darkRes.statementsByNodeID[darkBtn.id] == [
            #"m("from-tokens")"#,
            #"m("from-dark-supported")"#,
            "tint(#38bdf8)",
            #"m("from-utilities")"#,
        ])

        // In light mode, the media-guarded @import does not apply.
        let lightRes = LocalVSSEngine.resolve(
            root: darkRoot,
            compiled: darkCompiled,
            profile: FyreClientProfile(target: .ios, osVersion: "26.0", colorScheme: .light),
            capabilities: caps
        )
        #expect(lightRes.statementsByNodeID[darkBtn.id] == [
            #"m("from-tokens")"#,
            #"m("from-utilities")"#,
        ])

        // @import depth cap 8: chain s0 -> s1 -> ... -> s9 loads s0..s8 and skips s9 with warning.
        var depthSheets: [URL: String] = [:]
        for i in 0...9 {
            let u = try #require(URL(string: "https://app.example.com/s\(i).vss"))
            if i < 9 {
                depthSheets[u] = """
                @import "./s\(i + 1).vss";
                .btn { m("s\(i)"); }
                """
            } else {
                depthSheets[u] = #".btn { m("s9-blocked"); }"#
            }
        }
        let s0URL = try #require(URL(string: "https://app.example.com/s0.vss"))
        let depthCompiled = LocalVSSEngine.compile(
            sources: [VSSStylesheetSource(vss: depthSheets[s0URL]!, url: s0URL)],
            activeDialect: "swiftui"
        ) { url in
            depthSheets[url].map { .loaded(vss: $0, contentType: "text/swiftui+vss") } ?? .notFound
        }
        #expect(depthCompiled.diagnostics.contains { $0.message.contains("maximum @import depth") })
        let depthRes = LocalVSSEngine.resolve(
            root: darkRoot,
            compiled: depthCompiled,
            profile: FyreClientProfile(target: .ios, osVersion: "26.0")
        )
        let depthMods = (depthRes.statementsByNodeID[darkBtn.id] ?? nil) ?? []
        #expect(depthMods.contains(#"m("s8")"#) == true)
        #expect(depthMods.contains(#"m("s9-blocked")"#) == false)

        // @import cycle breaking: a.vss -> b.vss -> a.vss terminates cleanly with cycle diagnostic.
        let aURL = try #require(URL(string: "https://app.example.com/a.vss"))
        let bURL = try #require(URL(string: "https://app.example.com/b.vss"))
        let cycleSheets: [URL: String] = [
            aURL: #"@import "./b.vss"; .btn { m("a"); }"#,
            bURL: #"@import "./a.vss"; .btn { m("b"); }"#,
        ]
        let cycleCompiled = LocalVSSEngine.compile(
            sources: [VSSStylesheetSource(vss: cycleSheets[aURL]!, url: aURL)],
            activeDialect: "swiftui"
        ) { url in
            cycleSheets[url].map { .loaded(vss: $0, contentType: "text/swiftui+vss") } ?? .notFound
        }
        #expect(cycleCompiled.diagnostics.contains { $0.message.contains("cycle") })
        let cycleRes = LocalVSSEngine.resolve(
            root: darkRoot,
            compiled: cycleCompiled,
            profile: FyreClientProfile(target: .ios, osVersion: "26.0")
        )
        #expect(cycleRes.statementsByNodeID[darkBtn.id] == [#"m("b")"#, #"m("a")"#])
    }

    @Test("@media evaluates every standard and native platform feature, range syntax, OS version ranges, comma lists, and boolean combinators")
    func mediaQueryComprehensiveEvaluation() throws {
        func eval(
            _ query: String,
            profile: FyreClientProfile,
            viewport: FyreViewportMetrics? = nil
        ) -> Bool {
            let list = LocalVSSParser.parseMediaQueryList(query)
            return VSSMediaEvaluator.evaluate(list, profile: profile, viewport: viewport)
        }

        let visionProfile = FyreClientProfile(
            target: .visionos,
            osVersion: "26.1",
            input: .gaze,
            spatial: .immersive,
            orientation: .landscape,
            horizontalSizeClass: .regular,
            verticalSizeClass: .compact,
            displayGamut: .p3,
            colorScheme: .dark,
            contrast: .increased,
            reducedMotion: true,
            reducedTransparency: true,
            layoutDirection: .rtl
        )
        let wideVP = FyreViewportMetrics(width: 900, height: 600)

        // Standard CSS features
        #expect(eval("(prefers-color-scheme: dark)", profile: visionProfile) == true)
        #expect(eval("(prefers-color-scheme: light)", profile: visionProfile) == false)
        #expect(eval("(prefers-reduced-motion: reduce)", profile: visionProfile) == true)
        #expect(eval("(prefers-reduced-motion)", profile: visionProfile) == true)
        #expect(eval("(prefers-contrast: more)", profile: visionProfile) == true)
        #expect(eval("(prefers-contrast: no-preference)", profile: visionProfile) == false)
        #expect(eval("(prefers-reduced-transparency: reduce)", profile: visionProfile) == true)
        #expect(eval("(orientation: landscape)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("(orientation: portrait)", profile: visionProfile, viewport: FyreViewportMetrics(width: 390, height: 844)) == true)
        #expect(eval("(color-gamut: p3)", profile: visionProfile) == true)
        #expect(eval("(color-gamut: srgb)", profile: visionProfile) == true)
        #expect(eval("(color-gamut: rec2020)", profile: visionProfile) == false)
        #expect(eval("(hover: hover)", profile: visionProfile) == true)
        #expect(eval("(pointer: coarse)", profile: visionProfile) == true)

        // Native VSS platform features
        #expect(eval("(target: visionos)", profile: visionProfile) == true)
        #expect(eval("(target: ios)", profile: visionProfile) == false)
        #expect(eval("(input: gaze)", profile: visionProfile) == true)
        #expect(eval("(h-size: regular)", profile: visionProfile) == true)
        #expect(eval("(v-size: compact)", profile: visionProfile) == true)
        #expect(eval("(spatial: immersive)", profile: visionProfile) == true)
        #expect(eval("(spatial)", profile: visionProfile) == true)
        #expect(eval("(dir: rtl)", profile: visionProfile) == true)

        // Width/height min/max & range syntax & OS version comparisons
        #expect(eval("(min-width: 768px)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("(max-width: 768px)", profile: visionProfile, viewport: wideVP) == false)
        #expect(eval("(width >= 768px)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("(600px <= width <= 1024px)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("(600px <= width <= 800px)", profile: visionProfile, viewport: wideVP) == false)
        #expect(eval("(height = 600px)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("(os >= 26.0)", profile: visionProfile) == true)
        #expect(eval("(os >= 26.2)", profile: visionProfile) == false)
        #expect(eval("(18.0 <= os <= 26.1)", profile: visionProfile) == true)

        // Comma lists, and / or / not, media types
        #expect(eval("(target: watchos), (target: visionos)", profile: visionProfile) == true)
        #expect(eval("(target: ios) or (spatial: immersive)", profile: visionProfile) == true)
        #expect(eval("(target: visionos) and (prefers-color-scheme: dark) and (width >= 768px)", profile: visionProfile, viewport: wideVP) == true)
        #expect(eval("not (target: watchos)", profile: visionProfile) == true)
        #expect(eval("screen and (dir: rtl)", profile: visionProfile) == true)
        #expect(eval("print", profile: visionProfile) == false)
        #expect(eval("not print", profile: visionProfile) == true)

        // Hover/pointer derivation across macOS pointer & tvOS focus
        let macProfile = FyreClientProfile(target: .macos, osVersion: "15.0", input: .pointer, displayGamut: .srgb, colorScheme: .system)
        #expect(eval("(prefers-color-scheme: light)", profile: macProfile) == true)
        #expect(eval("(color-gamut: p3)", profile: macProfile) == false)
        #expect(eval("(hover: hover) and (pointer: fine)", profile: macProfile) == true)
        #expect(eval("(spatial: none)", profile: macProfile) == true)

        let tvProfile = FyreClientProfile(target: .tvos, osVersion: "18.0", input: .focus)
        #expect(eval("(hover: none) and (pointer: none)", profile: tvProfile) == true)
    }

    @Test("@supports evaluates element(), modifiers, boolean combinators, unknown=false, memoizes signature probe once, and invalidates on setDialectCapabilities")
    func supportsEvaluationMemoizationAndInvalidation() async throws {
        let probeCallCount = Mutex<Int>(0)
        let caps1 = FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: ["VStack", "GlassEffectContainer"],
            supportedModifiers: ["padding", "glassEffect", "tabViewStyle"],
            supportsModifierSignature: { query in
                probeCallCount.withLock { $0 += 1 }
                return query == "tabViewStyle(.sidebarAdaptable)"
            }
        )

        let vss = """
        @supports (element(GlassEffectContainer)) { .x { m("el-hit"); } }
        @supports (element(glasseffectcontainer)) { .x { m("el-wrong-case"); } }
        @supports (glassEffect()) { .x { m("bare-mod"); } }
        @supports not (unknownModifier()) { .x { m("not-unknown"); } }
        @supports (padding()) and (tabViewStyle(.sidebarAdaptable)) { .x { m("sig-1"); } }
        @supports (tabViewStyle(   .sidebarAdaptable   )) or (unknownModifier()) { .x { m("sig-2-same-normalized"); } }
        @supports (tabViewStyle(.unsupportedStyle)) { .x { m("sig-false"); } }
        @supports (not-valid-syntax???) { .x { m("malformed-false"); } }
        @supports not (not-valid-syntax???) { .x { m("not-malformed-false"); } }
        """

        // Direct engine check with shared VSSSupportsCache across multiple resolve() passes.
        let vml = #"<VStack id="x" class="x"/>"#
        let cache = VSSSupportsCache()
        let (root, compiled, res1) = try resolveStyles(
            vml: vml,
            vss: vss,
            capabilities: caps1,
            supportsCache: cache
        )
        let xNode = try #require(findByID("x", in: root))
        #expect(res1.statementsByNodeID[xNode.id] == [
            #"m("el-hit")"#,
            #"m("bare-mod")"#,
            #"m("not-unknown")"#,
            #"m("sig-1")"#,
            #"m("sig-2-same-normalized")"#,
        ])

        // Two distinct argument-bearing queries were evaluated once each (whitespace-variant hit cache!):
        // "tabViewStyle(.sidebarAdaptable)" and "tabViewStyle(.unsupportedStyle)".
        #expect(probeCallCount.withLock { $0 } == 2)

        // Second resolve() with the SAME cache MUST invoke the signature probe ZERO additional times.
        _ = LocalVSSEngine.resolve(
            root: root,
            compiled: compiled,
            profile: FyreClientProfile(target: .ios, osVersion: "26.0"),
            capabilities: caps1,
            supportsCache: cache
        )
        #expect(probeCallCount.withLock { $0 } == 2)

        // Now verify LocalVMLMockHost memoizes across recomputes and invalidates on setDialectCapabilities.
        let hostProbeCount = Mutex<Int>(0)
        let hostCaps1 = FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: ["VStack"],
            supportedModifiers: ["tabViewStyle"],
            supportsModifierSignature: { query in
                hostProbeCount.withLock { $0 += 1 }
                return query == "tabViewStyle(.sidebarAdaptable)"
            }
        )
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate
        await host.setDialectCapabilities(hostCaps1)

        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        let docVML = """
        <vml>
          <head>
            <style>
              @supports (tabViewStyle(.sidebarAdaptable)) {
                .tab { tabViewStyle(.sidebarAdaptable); }
              }
              @media (prefers-color-scheme: dark) {
                .tab { opacity(0.9); }
              }
            </style>
          </head>
          <body>
            <VStack id="t" class="tab"/>
          </body>
        </vml>
        """
        _ = host.loadVML(docVML, into: tabID)
        #expect(hostProbeCount.withLock { $0 } == 1)

        // Trigger style recomputation via profile change -> cached result MUST be reused (still 1 call!).
        await host.setClientProfile(FyreClientProfile(target: .ios, osVersion: "26.0", colorScheme: .dark))
        #expect(hostProbeCount.withLock { $0 } == 1)

        // Calling setDialectCapabilities MUST invalidate the memoization cache and re-probe!
        let hostProbeCount2 = Mutex<Int>(0)
        let hostCaps2 = FyreDialectCapabilities(
            dialect: "swiftui",
            supportedElements: ["VStack"],
            supportedModifiers: ["tabViewStyle"],
            supportsModifierSignature: { _ in
                hostProbeCount2.withLock { $0 += 1 }
                return false
            }
        )
        await host.setDialectCapabilities(hostCaps2)
        #expect(hostProbeCount2.withLock { $0 } == 1)

        // Recomputed tree no longer has tabViewStyle(.sidebarAdaptable).
        let updatedRoot = try #require(host.currentRoot(for: tabID))
        let updatedT = try #require(findByID("t", in: updatedRoot))
        #expect(updatedT.resolvedStyleStatements == ["opacity(0.9)"])
    }

    @Test("@font-face prefers native SFNT (.ttf/.otf/.ttc) over woff2, resolves relative URLs, maps weight/style/display, and delivers via hostDidDeclareFontFace")
    func fontFaceExtractionAndDelegateDelivery() async throws {
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate

        let sheetVSS = """
        @font-face {
          font-family: "BrandDisplay";
          src: local("BrandDisplay"),
               url("../fonts/BrandDisplay-Bold.woff2") format("woff2"),
               url("../fonts/BrandDisplay-Bold.ttf") format("truetype");
          font-weight: 700;
          font-style: italic;
          font-display: block;
        }
        @font-face {
          font-family: "BrandMono";
          src: url("/fonts/BrandMono.otf") format("opentype");
          font-weight: 600 800;
          font-style: oblique 12deg;
          font-display: optional;
        }
        @media (prefers-color-scheme: dark) {
          @font-face {
            font-family: "DarkOnlyFont";
            src: url("/fonts/Dark.ttc") format("collection");
            font-weight: bold;
            font-display: fallback;
          }
        }
        """
        host.registerStylesheet("/styles/fonts.vss", vss: sheetVSS, contentType: "text/vss")
        host.registerRoute(
            "/page",
            vml: """
            <vml>
              <head>
                <link rel="stylesheet" type="text/vss" href="/styles/fonts.vss"/>
              </head>
              <body><Text>Hello</Text></body>
            </vml>
            """
        )

        // Light mode first: BrandDisplay and BrandMono delivered, DarkOnlyFont deferred.
        await host.setClientProfile(FyreClientProfile(target: .macos, osVersion: "26.0", colorScheme: .light))
        let pageURL = try #require(URL(string: "https://app.example.com/page"))
        let tabID = try await host.createTab(initialURL: pageURL, geometry: GeometrySnapshot())

        #expect(delegate.fontFaces.count == 2)
        let displayFont = try #require(delegate.fontFaces.first { $0.descriptor.family == "BrandDisplay" })
        #expect(displayFont.descriptor.sourceURL == URL(string: "https://app.example.com/fonts/BrandDisplay-Bold.ttf"))
        #expect(displayFont.fileExtension == "ttf")
        #expect(displayFont.descriptor.weight == .bold)
        #expect(displayFont.descriptor.style == .italic)
        #expect(displayFont.descriptor.display == .block)

        let monoFont = try #require(delegate.fontFaces.first { $0.descriptor.family == "BrandMono" })
        #expect(monoFont.descriptor.sourceURL == URL(string: "https://app.example.com/fonts/BrandMono.otf"))
        #expect(monoFont.fileExtension == "otf")
        #expect(monoFont.descriptor.weight == .semibold)
        #expect(monoFont.descriptor.style == .oblique)
        #expect(monoFont.descriptor.display == .optional)

        // Switch to dark mode -> DarkOnlyFont is now emitted without re-emitting already-delivered fonts!
        await host.setClientProfile(FyreClientProfile(target: .macos, osVersion: "26.0", colorScheme: .dark))
        #expect(delegate.fontFaces.count == 3)
        let darkFont = try #require(delegate.fontFaces.last)
        #expect(darkFont.descriptor.family == "DarkOnlyFont")
        #expect(darkFont.descriptor.sourceURL == URL(string: "https://app.example.com/fonts/Dark.ttc"))
        #expect(darkFont.fileExtension == "ttc")
        #expect(darkFont.descriptor.weight == .bold)
        #expect(darkFont.descriptor.display == .fallback)
        _ = tabID
    }

    // MARK: - 6. Dialect Filtering, Offline Cache, Deep Trees & Interned Incremental Commits (§3, §12)

    @Test("Dialect filtering skips foreign +vss dialects and alternate/manifest links while applying swiftui+vss, text/vss, and omitted type")
    func dialectFilteringAndLinkRelRules() async throws {
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate

        host.registerStylesheet("/styles/compose.vss", vss: #".t { fillMaxWidth(); }"#, contentType: "text/compose+vss")
        host.registerStylesheet("/styles/swiftui.vss", vss: #".t { padding(12); }"#, contentType: "text/swiftui+vss; charset=utf-8")
        host.registerStylesheet("/styles/tokens.vss", vss: #":root { --op: 0.85; }"#, contentType: "text/vss")
        host.registerStylesheet("/styles/untyped.vss", vss: #".t { opacity(var(--op)); }"#, contentType: "text/swiftui+vss")
        host.registerStylesheet("/styles/alt.vss", vss: #".t { opacity(0.1); }"#, contentType: "text/swiftui+vss")
        host.registerStylesheet("/manifest.webmanifest", vss: #".t { opacity(0.2); }"#, contentType: "text/swiftui+vss")

        let vml = """
        <vml>
          <head>
            <link rel="stylesheet" type="text/compose+vss" href="/styles/compose.vss"/>
            <link rel="stylesheet" type="text/vss" href="/styles/tokens.vss"/>
            <link rel="stylesheet" type="text/swiftui+vss" href="/styles/swiftui.vss"/>
            <link rel="stylesheet" href="/styles/untyped.vss"/>
            <link rel="alternate stylesheet" type="text/swiftui+vss" href="/styles/alt.vss"/>
            <link rel="manifest" href="/manifest.webmanifest"/>
            <style type="text/compose+vss">.t { composeOnly(); }</style>
            <style type="text/swiftui+vss">.t { bold(); }</style>
          </head>
          <body>
            <Text id="target" class="t">Dialect Check</Text>
          </body>
        </vml>
        """
        host.registerRoute("/dialect", vml: vml)
        let dialectURL = try #require(URL(string: "https://app.example.com/dialect"))
        let tabID = try await host.createTab(
            initialURL: dialectURL,
            geometry: GeometrySnapshot()
        )
        let root = try #require(host.currentRoot(for: tabID))
        let target = try #require(findByID("target", in: root))
        #expect(target.resolvedStyleStatements == [
            "padding(12)",
            "opacity(0.85)",
            "bold()",
        ])
    }

    @Test("Offline cached stylesheets resolve offline, while failing/missing stylesheets warn and still render remaining sheets and inline styles (§13.5)")
    func offlineCachedAndFailingStylesheetDegradation() async throws {
        // 1. Offline mode with cached route + cached stylesheet succeeds cleanly, while uncached sheet warns without blocking render.
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate

        host.registerOfflineCachedRoute(
            "/offline",
            vml: """
            <vml>
              <head>
                <link rel="stylesheet" href="/styles/cached.vss"/>
                <link rel="stylesheet" href="/styles/uncached.vss"/>
              </head>
              <body>
                <Text id="msg" class="card" style="opacity(0.9);">Offline Ready</Text>
              </body>
            </vml>
            """
        )
        host.registerOfflineCachedStylesheet("/styles/cached.vss", vss: ".card { padding(16); }")
        host.registerStylesheet("/styles/uncached.vss", vss: ".card { padding(99); }")
        host.setSimulatedOffline(true)

        let offlineURL = try #require(URL(string: "https://app.example.com/offline"))
        let tabID = try await host.createTab(initialURL: offlineURL, geometry: GeometrySnapshot())

        let offlineRoot = try #require(host.currentRoot(for: tabID))
        let msg = try #require(findByID("msg", in: offlineRoot))
        #expect(msg.resolvedStyleStatements == ["padding(16)", "opacity(0.9)"])
        #expect(delegate.consoleEntries.contains { $0.level == .warning && $0.message.contains("/styles/uncached.vss") })

        // 2. Online mode with HTTP 500 failing external stylesheet logs warning and still renders remaining inline <style> + inline style="...".
        host.setSimulatedOffline(false)
        host.registerFailingStylesheet("/styles/broken.vss", statusCode: 500, message: "Internal Server Error")
        host.registerRoute(
            "/degraded",
            vml: """
            <vml>
              <head>
                <link rel="stylesheet" href="/styles/broken.vss"/>
                <style>.card { cornerRadius(8); }</style>
              </head>
              <body>
                <Text id="degradedMsg" class="card" style="padding(4);">Still Renders</Text>
              </body>
            </vml>
            """
        )
        await host.navigate(tabID: tabID, url: try #require(URL(string: "https://app.example.com/degraded")))
        let degradedRoot = try #require(host.currentRoot(for: tabID))
        let degradedMsg = try #require(findByID("degradedMsg", in: degradedRoot))
        #expect(degradedMsg.resolvedStyleStatements == ["cornerRadius(8)", "padding(4)"])
        #expect(delegate.consoleEntries.contains { $0.level == .warning && $0.message.contains("500") })
    }

    @Test("Iterative VSS resolution handles a 2,000-deep DOM tree with zero stack overflow")
    func iterativeResolutionOnDeep2000Tree() {
        let depth = 2_000
        var node = FyreSubtreeNode(
            id: FyreNodeID(depth),
            kind: .element,
            tagName: "Text",
            attributes: ["id": "leaf", "class": "deep-leaf"],
            children: [FyreSubtreeNode(id: FyreNodeID(depth + 1), kind: .text, textValue: "Bottom")]
        )
        for id in stride(from: depth - 1, through: 2, by: -1) {
            let attrs: [String: String] = (id == 2) ? ["class": "top"] : [:]
            node = FyreSubtreeNode(
                id: FyreNodeID(id),
                kind: .element,
                tagName: "VStack",
                attributes: attrs,
                children: [node]
            )
        }
        let doc = FyreSubtreeNode(id: 1, kind: .document, children: [node])

        let vss = """
        :root { --deep-pad: 12; }
        .top .deep-leaf { padding(var(--deep-pad)); }
        VStack > Text#leaf { bold(); }
        """
        let compiled = LocalVSSEngine.compile(sources: [VSSStylesheetSource(vss: vss)])
        let res = LocalVSSEngine.resolve(
            root: doc,
            compiled: compiled,
            profile: FyreClientProfile(target: .macos, osVersion: "26.0")
        )
        #expect(res.statementsByNodeID[FyreNodeID(depth)] == ["padding(12)", "bold()"])

        let attached = LocalVSSEngine.attachResolvedStyles(doc, resolvedByNodeID: res.statementsByNodeID)
        var cursor = attached
        while let first = cursor.children.first, cursor.id != FyreNodeID(depth) {
            cursor = first
        }
        #expect(cursor.id == FyreNodeID(depth))
        #expect(cursor.resolvedStyleStatements == ["padding(12)", "bold()"])
    }

    @Test("Live reactivity via LocalVMLMockHost emits atomic interned RenderCommits ONLY for affected nodes")
    func liveReactivityEmitsMinimalInternedCommits() async throws {
        let host = LocalVMLMockHost()
        let delegate = VSSRecordingDelegate()
        host.delegate = delegate

        await host.setClientProfile(FyreClientProfile(target: .ios, osVersion: "26.0", colorScheme: .light))
        let tabID = try await host.createTab(initialURL: nil, geometry: GeometrySnapshot())
        await host.setViewport(tabID: tabID, metrics: FyreViewportMetrics(width: 390, height: 844))

        let vml = """
        <vml>
          <head>
            <style><![CDATA[
              :root { --bg: #ffffff; }
              @media (prefers-color-scheme: dark) {
                :root { --bg: #0b1120; }
              }
              .themed { background(var(--bg)); }
              .responsive { padding(8); }
              @media (width >= 768px) {
                .responsive { padding(24); }
              }
              .badge { padding(attr(data-pad type(<number>), 4)); }
              .row.active { opacity(1); }
              .btn { scaleEffect(1.0); }
              .btn:hover { scaleEffect(1.05); }
              .input:focus { border(.blue); }
              .static { opacity(0.75); }
            ]]></style>
          </head>
          <body>
            <VStack id="container">
              <VStack id="themeBox" class="themed"/>
              <VStack id="respBox1" class="responsive"/>
              <VStack id="respBox2" class="responsive"/>
              <Text id="badge" class="badge" data-pad="6">New</Text>
              <HStack id="row" class="row"/>
              <Button id="btn" class="btn">Tap</Button>
              <TextField id="field" class="input"/>
              <Text id="untouched" class="static">Constant</Text>
            </VStack>
          </body>
        </vml>
        """

        let initialCommit = try #require(host.loadVML(vml, into: tabID))
        guard case let .resetDocument(root) = initialCommit.ops.first else {
            Issue.record("Expected resetDocument")
            return
        }

        let themeBoxID = try #require(findByID("themeBox", in: root)).id
        let respBox1ID = try #require(findByID("respBox1", in: root)).id
        let respBox2ID = try #require(findByID("respBox2", in: root)).id
        let badgeID = try #require(findByID("badge", in: root)).id
        let rowID = try #require(findByID("row", in: root)).id
        let btnID = try #require(findByID("btn", in: root)).id
        let fieldID = try #require(findByID("field", in: root)).id
        let untouchedID = try #require(findByID("untouched", in: root)).id

        func affectedNodeIDs(in commit: RenderCommit) -> Set<FyreNodeID> {
            var ids: Set<FyreNodeID> = []
            for op in commit.ops {
                if case let .setInternedStyles(nodeID, _) = op {
                    ids.insert(nodeID)
                }
            }
            return ids
        }

        func resolvedFromCommit(_ commit: RenderCommit, nodeID: FyreNodeID) -> [String]? {
            for op in commit.ops {
                if case let .setInternedStyles(id, indices) = op, id == nodeID {
                    return indices.map { commit.styleTable[$0] }
                }
            }
            return nil
        }

        // 1. Profile light -> dark updates ONLY themeBox (NOT untouched, badge, etc.).
        let beforeDark = delegate.commits.count
        await host.setClientProfile(FyreClientProfile(target: .ios, osVersion: "26.0", colorScheme: .dark))
        #expect(delegate.commits.count == beforeDark + 1)
        let darkCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: darkCommit) == [themeBoxID])
        #expect(resolvedFromCommit(darkCommit, nodeID: themeBoxID) == ["background(#0b1120)"])
        #expect(!affectedNodeIDs(in: darkCommit).contains(untouchedID))

        // 2. Viewport compact (390) -> wide (1024) updates BOTH respBox1 and respBox2 with shared interned styleTable!
        let beforeWide = delegate.commits.count
        await host.setViewport(tabID: tabID, metrics: FyreViewportMetrics(width: 1024, height: 768))
        #expect(delegate.commits.count == beforeWide + 1)
        let wideCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: wideCommit) == [respBox1ID, respBox2ID])
        // Shared deduplication: only 2 unique statements ("padding(8)", "padding(24)") in styleTable for 2 nodes!
        #expect(wideCommit.styleTable == ["padding(8)", "padding(24)"])
        #expect(resolvedFromCommit(wideCommit, nodeID: respBox1ID) == ["padding(8)", "padding(24)"])
        #expect(resolvedFromCommit(wideCommit, nodeID: respBox2ID) == ["padding(8)", "padding(24)"])

        // 3. emitOps class mutation updates ONLY row.
        let beforeClass = delegate.commits.count
        host.emitOps(tabID: tabID, ops: [.setAttribute(nodeID: rowID, name: "class", value: "row active")])
        #expect(delegate.commits.count == beforeClass + 2)
        let classStyleCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: classStyleCommit) == [rowID])
        #expect(resolvedFromCommit(classStyleCommit, nodeID: rowID) == ["opacity(1)"])

        // 4. emitOps data-pad attribute mutation updates ONLY badge (attr() reactivity).
        let beforeAttr = delegate.commits.count
        host.emitOps(tabID: tabID, ops: [.setAttribute(nodeID: badgeID, name: "data-pad", value: "20")])
        #expect(delegate.commits.count == beforeAttr + 2)
        let attrStyleCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: attrStyleCommit) == [badgeID])
        #expect(resolvedFromCommit(attrStyleCommit, nodeID: badgeID) == ["padding(20)"])

        // 5. dispatchInput(.hover) updates ONLY btn.
        let beforeHover = delegate.commits.count
        await host.dispatchInput(tabID: tabID, event: .hover(nodeID: btnID, isHovering: true))
        #expect(delegate.commits.count == beforeHover + 1)
        let hoverCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: hoverCommit) == [btnID])
        #expect(resolvedFromCommit(hoverCommit, nodeID: btnID) == ["scaleEffect(1.0)", "scaleEffect(1.05)"])

        // 6. dispatchInput(.focus) updates ONLY field.
        let beforeFocus = delegate.commits.count
        await host.dispatchInput(tabID: tabID, event: .focus(nodeID: fieldID))
        #expect(delegate.commits.count == beforeFocus + 1)
        let focusCommit = try #require(delegate.commits.last)
        #expect(affectedNodeIDs(in: focusCommit) == [fieldID])
        #expect(resolvedFromCommit(focusCommit, nodeID: fieldID) == ["border(.blue)"])

        // Verify untouched node was NEVER emitted in any follow-up style commit.
        for followUp in delegate.commits.dropFirst() {
            #expect(!affectedNodeIDs(in: followUp).contains(untouchedID))
        }
    }
}

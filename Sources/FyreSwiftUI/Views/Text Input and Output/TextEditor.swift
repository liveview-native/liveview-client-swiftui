//
//  TextEditor.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A multi-line, long-form text editor with optional rich Markdown editing on OS 26+.
///
/// ## Attributes
/// * `value` / `text` — plain text or Markdown string (single source of truth in `FyreControlState.text`)
/// * `rich` — opt-in boolean (`rich="true"`) enabling rich `AttributedString` editing on iOS/macOS/visionOS 26+
/// * `format` — set `format="markdown"` to opt in to rich Markdown editing on iOS/macOS/visionOS 26+
struct TextEditor: View {
    private struct ControlSyncSnapshot: Equatable {
        let revision: UInt64
        let text: String
    }

    private struct MarkdownRunStyle: Equatable {
        var isBold: Bool = false
        var isItalic: Bool = false
        var isCode: Bool = false
        var isStrikethrough: Bool = false
        var link: URL?

        var hasFormatting: Bool {
            isBold || isItalic || isCode || isStrikethrough || link != nil
        }
    }

    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    #if os(iOS) || os(macOS) || os(visionOS)
    @Environment(\.fontResolutionContext) private var fontResolutionContext
    #endif
    @FocusState private var isFocused: Bool
    @State private var draftState = FyreTextDraftState()
    @State private var richDraft: AttributedString
    @State private var richDraftSourceMarkdown: String

    init(node: FyreNode) {
        self.node = node
        let initialText = Self.resolveText(for: node)
        let isRich = Self.isRichTextMode(for: node)
        self._richDraft = State(initialValue: isRich ? Self.attributedString(fromMarkdown: initialText) : AttributedString())
        self._richDraftSourceMarkdown = State(initialValue: isRich ? initialText : "")
    }

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var isRichTextMode: Bool {
        Self.isRichTextMode(for: node)
    }

    private var currentText: String {
        Self.resolveText(for: node)
    }

    private var textBinding: Binding<String> {
        Binding(
            get: {
                draftState.displayedText(authoritative: currentText)
            },
            set: { newValue in
                applyPlainLocalEdit(newValue)
            }
        )
    }

    #if os(iOS) || os(macOS) || os(visionOS)
    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    private var richTextBinding: Binding<AttributedString> {
        Binding(
            get: {
                let displayed = draftState.displayedText(authoritative: currentText)
                if richDraftSourceMarkdown == displayed {
                    return richDraft
                }
                return Self.attributedString(fromMarkdown: displayed)
            },
            set: { newAttributed in
                guard !isDisabled else { return }
                richDraft = newAttributed
                let markdown = Self.markdown(from: newAttributed, fontContext: fontResolutionContext)
                richDraftSourceMarkdown = markdown
                applyPlainLocalEdit(markdown)
            }
        )
    }
    #endif

    private func applyPlainLocalEdit(_ newValue: String) {
        guard !isDisabled else { return }
        let displayed = draftState.displayedText(authoritative: currentText)
        guard newValue != displayed || newValue != currentText else {
            return
        }
        let shouldDispatch = draftState.applyLocalEdit(
            newValue,
            authoritative: currentText,
            isDisabled: isDisabled,
            hasSession: activeSession != nil
        )
        if shouldDispatch || activeSession == nil {
            FyreControlHelpers.editControl(
                node,
                state: .text(value: newValue),
                session: session,
                fyreContext: fyreContext,
                isFrozenSnapshot: isFrozenSnapshot
            )
        }
    }

    private func syncRichDraftIfNeeded(for text: String, force: Bool = false) {
        guard isRichTextMode else { return }
        if force || richDraftSourceMarkdown != text {
            richDraft = Self.attributedString(fromMarkdown: text)
            richDraftSourceMarkdown = text
        }
    }

    #if os(iOS) || os(macOS) || os(visionOS)
    @ViewBuilder
    private var editorView: some View {
        if isRichTextMode {
            if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
                SwiftUI.TextEditor(text: richTextBinding)
            } else {
                SwiftUI.TextEditor(text: textBinding)
            }
        } else {
            SwiftUI.TextEditor(text: textBinding)
        }
    }
    #endif

    var body: some View {
        #if os(iOS) || os(macOS) || os(visionOS)
        editorView
            .focused($isFocused)
            .onAppear {
                if !draftState.hasLocalDraft || !isFocused {
                    draftState.syncFromAuthoritative(
                        currentText,
                        serverSyncRevision: node.serverControlSyncRevision
                    )
                    syncRichDraftIfNeeded(for: currentText)
                }
                let shouldFocus = !isDisabled && activeSession?.store.focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
            .onChange(of: node.id) { _, _ in
                draftState.syncFromAuthoritative(
                    currentText,
                    serverSyncRevision: node.serverControlSyncRevision
                )
                syncRichDraftIfNeeded(for: currentText, force: true)
            }
            .onChange(of: node.instanceID) { _, _ in
                draftState.syncFromAuthoritative(
                    currentText,
                    serverSyncRevision: node.serverControlSyncRevision
                )
                syncRichDraftIfNeeded(for: currentText, force: true)
            }
            .onChange(of: isRichTextMode) { _, nowRich in
                if nowRich {
                    let displayed = draftState.displayedText(authoritative: currentText)
                    richDraft = Self.attributedString(fromMarkdown: displayed)
                    richDraftSourceMarkdown = displayed
                }
            }
            .onChange(of: ControlSyncSnapshot(revision: node.serverControlSyncRevision, text: currentText)) { _, snapshot in
                draftState.handleAuthoritativeChange(
                    snapshot.text,
                    isFocused: isFocused,
                    serverSyncRevision: snapshot.revision
                )
                let nextDisplayed = draftState.displayedText(authoritative: snapshot.text)
                syncRichDraftIfNeeded(for: nextDisplayed)
            }
            .onChange(of: isDisabled) { _, disabled in
                if disabled && isFocused {
                    isFocused = false
                }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused {
                    draftState.handleBlur(
                        authoritative: currentText,
                        serverSyncRevision: node.serverControlSyncRevision
                    )
                    syncRichDraftIfNeeded(for: currentText)
                }
                guard !isFrozenSnapshot && !fyreContext.isFrozenSnapshot else { return }
                guard let activeSession else { return }
                if focused {
                    guard !isDisabled else {
                        isFocused = false
                        return
                    }
                    if activeSession.pendingFocusNodeID != node.id {
                        activeSession.setFocus(node.id)
                    }
                } else {
                    let targetNodeID = node.id
                    Task { @MainActor in
                        if !isFocused && activeSession.pendingFocusNodeID == targetNodeID {
                            activeSession.setFocus(nil)
                        }
                    }
                }
            }
            .onChange(of: activeSession?.store.focusedNodeID) { _, focusedNodeID in
                let shouldFocus = !isDisabled && focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
        #else
        EmptyView()
        #endif
    }

    // MARK: - Rich Text / Markdown Helpers

    @MainActor
    static func resolveText(for node: FyreNode) -> String {
        if case let .text(value, _, _) = node.controlState {
            return value
        }
        return node.attributeValue(for: "value")
            ?? node.attributeValue(for: "text")
            ?? ""
    }

    @MainActor
    static func isRichTextMode(for node: FyreNode) -> Bool {
        if let rawRich = node.attributeValue(for: "rich") {
            let normalized = rawRich.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized == "false" || normalized == "0" || normalized == "no" {
                return false
            }
            return true
        }
        if let rawFormat = node.attributeValue(for: "format") {
            let normalized = rawFormat.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return normalized == "markdown"
        }
        return false
    }

    static func attributedString(fromMarkdown markdown: String) -> AttributedString {
        guard !markdown.isEmpty else { return AttributedString() }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let parsed = try? AttributedString(markdown: markdown, options: options) {
            return parsed
        }
        return AttributedString(markdown)
    }

    static func markdown(
        from attributed: AttributedString,
        fontContext: Font.Context? = nil
    ) -> String {
        guard !attributed.characters.isEmpty else { return "" }

        var segments: [(text: String, style: MarkdownRunStyle)] = []
        for run in attributed.runs {
            let runText = String(attributed[run.range].characters)
            guard !runText.isEmpty else { continue }

            let intent = run.inlinePresentationIntent ?? []
            var style = MarkdownRunStyle(
                isBold: intent.contains(.stronglyEmphasized),
                isItalic: intent.contains(.emphasized),
                isCode: intent.contains(.code),
                isStrikethrough: intent.contains(.strikethrough) || run.strikethroughStyle != nil,
                link: run.link
            )

            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *),
               let font = run.font,
               let fontContext
            {
                let resolved = font.resolve(in: fontContext)
                if resolved.isBold { style.isBold = true }
                if resolved.isItalic { style.isItalic = true }
                if resolved.isMonospaced { style.isCode = true }
            }

            if let lastIndex = segments.indices.last, segments[lastIndex].style == style {
                segments[lastIndex].text.append(runText)
            } else {
                segments.append((text: runText, style: style))
            }
        }

        var output = ""
        for segment in segments {
            output.append(wrapStyledSegment(segment.text, style: segment.style))
        }
        return output
    }

    private static func wrapStyledSegment(_ text: String, style: MarkdownRunStyle) -> String {
        guard !text.isEmpty, style.hasFormatting else { return text }

        if text.contains("\n") {
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            return lines.map { wrapSingleLineSegment(String($0), style: style) }.joined(separator: "\n")
        }
        return wrapSingleLineSegment(text, style: style)
    }

    private static func wrapSingleLineSegment(_ text: String, style: MarkdownRunStyle) -> String {
        guard !text.isEmpty else { return text }

        let scalars = text.unicodeScalars
        var start = scalars.startIndex
        while start < scalars.endIndex && (scalars[start] == " " || scalars[start] == "\t") {
            start = scalars.index(after: start)
        }
        var end = scalars.endIndex
        while end > start {
            let prev = scalars.index(before: end)
            if scalars[prev] == " " || scalars[prev] == "\t" {
                end = prev
            } else {
                break
            }
        }

        guard start < end else {
            return text
        }

        let leading = String(scalars[scalars.startIndex..<start])
        let core = String(scalars[start..<end])
        let trailing = String(scalars[end..<scalars.endIndex])

        var result = core
        if style.isCode {
            if result.contains("`") {
                let needsPadding = result.hasPrefix("`") || result.hasSuffix("`")
                result = needsPadding ? "`` \(result) ``" : "``\(result)``"
            } else {
                result = "`\(result)`"
            }
        }
        if style.isBold && style.isItalic {
            result = "***\(result)***"
        } else if style.isBold {
            result = "**\(result)**"
        } else if style.isItalic {
            result = "*\(result)*"
        }
        if style.isStrikethrough {
            result = "~~\(result)~~"
        }
        if let link = style.link {
            result = "[\(result)](\(link.absoluteString))"
        }
        return leading + result + trailing
    }
}

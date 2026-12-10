//
//  TextField.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A form element for entering text or formatted values.
///
/// ## Attributes
/// * `value` / `text`
/// * `prompt`
/// * `axis` (`horizontal`, `vertical`)
/// * `format` (`dateTime`, `url`, `iso8601`, `number`, `percent`, `currency`, `name`)
/// * `currencyCode`
/// * `nameStyle` (`short`, `medium`, `long`, `abbreviated`)
struct TextField: View {
    private struct ControlSyncSnapshot: Equatable {
        let revision: UInt64
        let text: String
    }

    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @Environment(\.fyreContext) private var fyreContext
    @Environment(\.fyreIsFrozenSnapshot) private var isFrozenSnapshot
    @FocusState private var isFocused: Bool
    @State private var draftState = FyreTextDraftState()

    private var activeSession: FyreTabSession? {
        session ?? fyreContext.session
    }

    private var isDisabled: Bool {
        FyreControlHelpers.isDisabled(node)
    }

    private var currentText: String {
        if case let .text(value, _, _) = node.controlState {
            return value
        }
        return node.attributeValue(for: "value")
            ?? node.attributeValue(for: "text")
            ?? ""
    }

    private var axis: Axis {
        node.attributeValue(for: "axis", strategy: .axis) ?? .horizontal
    }

    private var prompt: String? {
        node.attributeValue(for: "prompt")
    }

    private var format: String? {
        node.attributeValue(for: "format")
    }

    private var currencyCode: String? {
        guard let raw = node.attributeValue(for: "currencyCode")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private var nameStyle: PersonNameComponents.FormatStyle.Style {
        node.attributeValue(for: "nameStyle", strategy: PersonNameComponentsFormatStyleStyleParseStrategy()) ?? .medium
    }

    var body: some View {
        field
            .focused($isFocused)
            .onAppear {
                if !draftState.hasLocalDraft || !isFocused {
                    draftState.syncFromAuthoritative(
                        currentText,
                        serverSyncRevision: node.serverControlSyncRevision
                    )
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
            }
            .onChange(of: node.instanceID) { _, _ in
                draftState.syncFromAuthoritative(
                    currentText,
                    serverSyncRevision: node.serverControlSyncRevision
                )
            }
            .onChange(of: ControlSyncSnapshot(revision: node.serverControlSyncRevision, text: currentText)) { _, snapshot in
                draftState.handleAuthoritativeChange(
                    snapshot.text,
                    isFocused: isFocused,
                    serverSyncRevision: snapshot.revision
                )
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
    }

    @ViewBuilder
    private var field: some View {
        if let format {
            switch format {
            case "dateTime":
                let style: Date.FormatStyle = .dateTime
                SwiftUI.TextField(
                    value: valueBinding(format: style, fallbackParse: FyreDateParsing.parseISO8601DateTime),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "url":
                let style: URL.FormatStyle = .url
                SwiftUI.TextField(
                    value: valueBinding(format: style),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "iso8601":
                let style = Date.ISO8601FormatStyle()
                SwiftUI.TextField(
                    value: valueBinding(format: style, fallbackParse: FyreDateParsing.parseISO8601DateTime),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "number":
                let style: FloatingPointFormatStyle<Double> = .number
                SwiftUI.TextField(
                    value: valueBinding(format: style, fallbackParse: { FyreNumberParsing.parseDouble($0) }),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "percent":
                let style: FloatingPointFormatStyle<Double>.Percent = .percent
                SwiftUI.TextField(
                    value: valueBinding(format: style, fallbackParse: { FyreNumberParsing.parseDouble($0) }),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "currency":
                if let currencyCode, !currencyCode.isEmpty {
                    let style: FloatingPointFormatStyle<Double>.Currency = .currency(code: currencyCode)
                    SwiftUI.TextField(
                        value: valueBinding(format: style, fallbackParse: { FyreNumberParsing.parseDouble($0) }),
                        format: style,
                        prompt: prompt.map(SwiftUI.Text.init)
                    ) {
                        label
                    }
                } else {
                    plainField
                }
            case "name":
                let style: PersonNameComponents.FormatStyle = .name(style: nameStyle)
                SwiftUI.TextField(
                    value: valueBinding(format: style),
                    format: style,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            default:
                plainField
            }
        } else {
            plainField
        }
    }

    private var plainField: some View {
        SwiftUI.TextField(
            text: textBinding,
            prompt: prompt.map(SwiftUI.Text.init),
            axis: axis
        ) {
            label
        }
    }

    private var label: some View {
        node.childrenViews()
            .environment(\.fyreStackAxis, nil)
    }

    // MARK: - Binding Helpers

    private func valueBinding<S: ParseableFormatStyle>(
        format: S,
        fallbackParse: ((String) -> S.FormatInput?)? = nil
    ) -> Binding<S.FormatInput?> where S.FormatOutput == String {
        Binding(
            get: {
                let text = draftState.displayedText(authoritative: currentText)
                guard !text.isEmpty else { return nil }
                if let parsed = try? format.parseStrategy.parse(text) {
                    return parsed
                }
                return fallbackParse?(text)
            },
            set: { newValue in
                guard !isDisabled else { return }
                let formatted = newValue.map(format.format) ?? ""
                let displayed = draftState.displayedText(authoritative: currentText)
                guard formatted != currentText || formatted != displayed else {
                    return
                }
                let shouldDispatch = draftState.applyLocalEdit(
                    formatted,
                    authoritative: currentText,
                    isDisabled: isDisabled,
                    hasSession: activeSession != nil
                )
                if shouldDispatch || activeSession == nil {
                    FyreControlHelpers.editControl(
                        node,
                        state: .text(value: formatted),
                        session: session,
                        fyreContext: fyreContext,
                        isFrozenSnapshot: isFrozenSnapshot
                    )
                }
            }
        )
    }

    private var textBinding: Binding<String> {
        Binding(
            get: {
                draftState.displayedText(authoritative: currentText)
            },
            set: { newValue in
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
        )
    }
}

extension ParseStrategy where Self == AxisParseStrategy {
    static var axis: AxisParseStrategy { AxisParseStrategy() }
}

struct AxisParseStrategy: ParseStrategy, Sendable {
    typealias ParseInput = String
    typealias ParseOutput = Axis

    func parse(_ value: String) throws -> Axis {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix(".") ? String(trimmed.dropFirst()) : trimmed
        switch normalized {
        case "horizontal":
            return .horizontal
        case "vertical":
            return .vertical
        default:
            throw FyreControlParseError()
        }
    }
}

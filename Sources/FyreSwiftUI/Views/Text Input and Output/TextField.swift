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
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?
    @FocusState private var isFocused: Bool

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
        node.attributeValue(for: "currencyCode")
    }

    private var nameStyle: PersonNameComponents.FormatStyle.Style? {
        node.attributeValue(for: "nameStyle", strategy: PersonNameComponentsFormatStyleStyleParseStrategy())
    }

    var body: some View {
        field
            .focused($isFocused)
            .onAppear {
                let shouldFocus = session?.store.focusedNodeID == node.id
                if isFocused != shouldFocus {
                    isFocused = shouldFocus
                }
            }
            .onChange(of: isFocused) { _, focused in
                guard let session else { return }
                if focused {
                    if session.store.focusedNodeID != node.id {
                        session.setFocus(node.id)
                    }
                } else if session.store.focusedNodeID == nil || session.store.focusedNodeID == node.id {
                    session.setFocus(nil)
                }
            }
            .onChange(of: session?.store.focusedNodeID) { _, focusedNodeID in
                let shouldFocus = focusedNodeID == node.id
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
                SwiftUI.TextField(
                    value: valueBinding(format: .dateTime),
                    format: .dateTime,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "url":
                SwiftUI.TextField(
                    value: valueBinding(format: .url),
                    format: .url,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "iso8601":
                SwiftUI.TextField(
                    value: valueBinding(format: Date.ISO8601FormatStyle()),
                    format: .iso8601,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "number":
                SwiftUI.TextField(
                    value: valueBinding(format: .number),
                    format: .number,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "percent":
                SwiftUI.TextField(
                    value: valueBinding(format: .percent),
                    format: .percent,
                    prompt: prompt.map(SwiftUI.Text.init)
                ) {
                    label
                }
            case "currency":
                if let currencyCode {
                    SwiftUI.TextField(
                        value: valueBinding(format: .currency(code: currencyCode)),
                        format: .currency(code: currencyCode),
                        prompt: prompt.map(SwiftUI.Text.init)
                    ) {
                        label
                    }
                } else {
                    plainField
                }
            case "name":
                if let nameStyle {
                    SwiftUI.TextField(
                        value: valueBinding(format: .name(style: nameStyle)),
                        format: .name(style: nameStyle),
                        prompt: prompt.map(SwiftUI.Text.init)
                    ) {
                        label
                    }
                } else {
                    plainField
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
    }

    // MARK: - Binding Helpers

    private func valueBinding<S: ParseableFormatStyle>(format: S) -> Binding<S.FormatInput?> where S.FormatOutput == String {
        Binding(
            get: {
                guard !currentText.isEmpty else { return nil }
                return try? format.parseStrategy.parse(currentText)
            },
            set: { newValue in
                let formatted = newValue.map(format.format) ?? ""
                session?.editControl(node.id, state: .text(value: formatted))
            }
        )
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { currentText },
            set: { newValue in
                session?.editControl(node.id, state: .text(value: newValue))
            }
        )
    }
}

extension ParseStrategy where Self == AxisParseStrategy {
    static var axis: AxisParseStrategy { AxisParseStrategy() }
}

struct AxisParseStrategy: ParseStrategy {
    typealias ParseInput = String
    typealias ParseOutput = Axis

    func parse(_ value: String) throws -> Axis {
        let normalized = value.hasPrefix(".") ? String(value.dropFirst()) : value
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

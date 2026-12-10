//
//  Toggle.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// A form element that controls a boolean value.
///
/// ## Attributes
/// * `isOn` / `checked`
struct Toggle: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var currentIsOn: Bool {
        if case let .checked(value) = node.controlState {
            return value
        }
        return node.boolAttribute("isOn") || node.boolAttribute("checked")
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { currentIsOn },
            set: { newValue in
                session?.editControl(node.id, state: .checked(newValue))
            }
        )
    }

    var body: some View {
        SwiftUI.Toggle(isOn: isOn) {
            node.childrenViews()
        }
    }
}

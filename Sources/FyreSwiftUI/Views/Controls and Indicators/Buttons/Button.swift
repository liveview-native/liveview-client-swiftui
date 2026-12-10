//
//  Button.swift
//  FyreSwiftUI
//

import SwiftUI
import FyreBridge

/// `<Button>`, activates the bound Fyre element when tapped.
///
/// ## Attributes
/// * `role` - Optional semantic role (`destructive`, `cancel`, `close`, `confirm`).
struct Button: View {
    let node: FyreNode

    @Environment(FyreTabSession.self) private var session: FyreTabSession?

    private var role: ButtonRole? {
        node.attributeValue(for: "role", strategy: .buttonRole)
    }

    var body: some View {
        SwiftUI.Button(role: role) {
            if let session {
                session.activate(node.id)
            } else {
                FyreDiagnostics.emit(
                    severity: .error,
                    category: .environment,
                    code: "FYRE-ENV-001",
                    message: "Button tap ignored because FyreTabSession is missing from SwiftUI environment.",
                    hint: "Host this view inside FyreView or propagate .fyreSessionEnvironment(session) across modal/navigation boundaries.",
                    node: node,
                    dedupeKey: "btn-no-session:\(node.id)"
                )
            }
        } label: {
            node.childrenViews()
        }
    }
}

extension ParseStrategy where Self == ButtonRoleParseStrategy {
    static var buttonRole: ButtonRoleParseStrategy { ButtonRoleParseStrategy() }
}

struct ButtonRoleParseStrategy: ParseStrategy {
    typealias ParseInput = String
    typealias ParseOutput = ButtonRole

    func parse(_ value: String) throws -> ButtonRole {
        let normalizedValue = value.hasPrefix(".") ? String(value.dropFirst()) : value

        switch normalizedValue {
        case "cancel":
            return .cancel
        case "destructive":
            return .destructive
        case "close":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return .close
            }
            throw FyreControlParseError()
        case "confirm":
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return .confirm
            }
            throw FyreControlParseError()
        default:
            throw FyreControlParseError()
        }
    }
}

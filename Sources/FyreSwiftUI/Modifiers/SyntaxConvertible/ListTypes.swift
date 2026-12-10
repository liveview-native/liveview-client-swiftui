import SwiftUI

// MARK: - ControlSize

extension ControlSize: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ControlSize") else {
            return nil
        }

        switch name {
        case "mini":
            self = .mini
        case "small":
            self = .small
        case "regular":
            self = .regular
        case "large":
            self = .large
        case "extraLarge":
            if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *) {
                self = .extraLarge
            } else {
                return nil
            }
        default:
            return nil
        }
    }
}

// MARK: - AnyListStyle

/// Type-erased list style for runtime parsing.
/// Uses an enum internally since ListStyle has internal protocol requirements.
public struct AnyListStyle: @unchecked Sendable {
    enum Style {
        case automatic
        case plain
        case inset
        case insetGrouped
        case sidebar
        case grouped
        case bordered
    }
    
    let style: Style
    
    init(_ style: Style) {
        self.style = style
    }
}

extension AnyListStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "ListStyle") else {
            return nil
        }

        switch name {
        case "automatic":
            self.style = .automatic
        case "plain":
            self.style = .plain
        case "inset":
            self.style = .inset
        case "insetGrouped":
            self.style = .insetGrouped
        case "sidebar":
            self.style = .sidebar
        case "grouped":
            self.style = .grouped
        case "bordered":
            self.style = .bordered
        default:
            return nil
        }
    }
}

// MARK: - AnyTableStyle

#if os(iOS) || os(macOS) || os(visionOS)
/// Type-erased table style for runtime parsing.
@available(iOS 16.0, macOS 12.0, visionOS 1.0, *)
public struct AnyTableStyle: @unchecked Sendable {
    enum Style {
        case automatic
        case inset
        #if os(macOS)
        case bordered
        #endif
    }
    
    let style: Style
    
    init(_ style: Style) {
        self.style = style
    }
}

@available(iOS 16.0, macOS 12.0, visionOS 1.0, *)
extension AnyTableStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "TableStyle") else {
            return nil
        }

        switch name {
        case "automatic":
            self.style = .automatic
        case "inset":
            self.style = .inset
        #if os(macOS)
        case "bordered":
            self.style = .bordered
        #endif
        default:
            return nil
        }
    }
}
#endif

// MARK: - VerticalEdge.Set

extension VerticalEdge.Set: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        // Handle flat array syntax like [.top, .bottom] or [] (rejects nested arrays)
        if case .array(let elements) = syntax {
            var combined = VerticalEdge.Set()
            for element in elements {
                guard let edge = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(edge)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> VerticalEdge.Set? {
        guard let name = syntax.memberName(allowingBase: "VerticalEdge.Set") else {
            return nil
        }

        switch name {
        case "all":
            return .all
        case "top":
            return .top
        case "bottom":
            return .bottom
        default:
            return nil
        }
    }
}

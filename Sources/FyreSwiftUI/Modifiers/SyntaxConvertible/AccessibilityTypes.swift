import SwiftUI
import Accessibility

// MARK: - AccessibilityTraits

extension AccessibilityTraits: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle single trait like .isButton or AccessibilityTraits.isButton
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        // Handle flat array of traits like [.isButton, .isHeader] or [] (rejects nested arrays)
        if case .array(let elements) = syntax {
            var combined = AccessibilityTraits()
            for element in elements {
                guard let trait = Self.parseSingle(element) else {
                    return nil
                }
                _ = combined.insert(trait)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> AccessibilityTraits? {
        guard let name = syntax.memberName(allowingBase: "AccessibilityTraits") else {
            return nil
        }
        return Self.trait(for: name)
    }

    private static func trait(for name: String) -> AccessibilityTraits? {
        switch name {
        case "isButton":
            return .isButton
        case "isHeader":
            return .isHeader
        case "isSelected":
            return .isSelected
        case "isLink":
            return .isLink
        case "isSearchField":
            return .isSearchField
        case "isImage":
            return .isImage
        case "playsSound":
            return .playsSound
        case "isKeyboardKey":
            return .isKeyboardKey
        case "isStaticText":
            return .isStaticText
        case "isSummaryElement":
            return .isSummaryElement
        case "updatesFrequently":
            return .updatesFrequently
        case "startsMediaSession":
            return .startsMediaSession
        case "allowsDirectInteraction":
            return .allowsDirectInteraction
        case "causesPageTurn":
            return .causesPageTurn
        case "isModal":
            return .isModal
        case "isToggle":
            if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *) {
                return .isToggle
            } else {
                return nil
            }
        case "isTabBar":
            if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, visionOS 1.0, *) {
                return .isTabBar
            } else {
                return nil
            }
        default:
            return nil
        }
    }
}

// MARK: - AccessibilityChildBehavior

extension AccessibilityChildBehavior: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AccessibilityChildBehavior") else {
            return nil
        }

        switch name {
        case "ignore":
            self = .ignore
        case "combine":
            self = .combine
        case "contain":
            self = .contain
        default:
            return nil
        }
    }
}

// MARK: - AccessibilityHeadingLevel

extension AccessibilityHeadingLevel: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AccessibilityHeadingLevel") else {
            return nil
        }

        switch name {
        case "unspecified": self = .unspecified
        case "h1": self = .h1
        case "h2": self = .h2
        case "h3": self = .h3
        case "h4": self = .h4
        case "h5": self = .h5
        case "h6": self = .h6
        default: return nil
        }
    }
}

// MARK: - AccessibilityTextContentType

extension AccessibilityTextContentType: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AccessibilityTextContentType") else {
            return nil
        }

        switch name {
        case "plain": self = .plain
        case "console": self = .console
        case "fileSystem": self = .fileSystem
        case "messaging": self = .messaging
        case "narrative": self = .narrative
        case "sourceCode": self = .sourceCode
        case "spreadsheet": self = .spreadsheet
        case "wordProcessing": self = .wordProcessing
        default: return nil
        }
    }
}

// MARK: - AccessibilityDirectTouchOptions

extension AccessibilityDirectTouchOptions: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        if let single = Self.parseSingle(syntax) {
            self = single
            return
        }

        if case .array(let elements) = syntax {
            var combined = AccessibilityDirectTouchOptions()
            for element in elements {
                guard let option = Self.parseSingle(element) else {
                    return nil
                }
                combined.formUnion(option)
            }
            self = combined
            return
        }

        return nil
    }

    private static func parseSingle(_ syntax: ModifierExpr) -> AccessibilityDirectTouchOptions? {
        guard let name = syntax.memberName(allowingBase: "AccessibilityDirectTouchOptions") else {
            return nil
        }

        switch name {
        case "silentOnTouch": return .silentOnTouch
        case "requiresActivation": return .requiresActivation
        default: return nil
        }
    }
}

// MARK: - AccessibilityActionCategory

extension AccessibilityActionCategory: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AccessibilityActionCategory") else {
            return nil
        }

        switch name {
        case "default": self = .default
        case "edit": self = .edit
        default: return nil
        }
    }
}

// MARK: - AccessibilitySystemRotor

extension AccessibilitySystemRotor: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "AccessibilitySystemRotor") else {
            return nil
        }

        switch name {
        case "links": self = .links
        case "headings": self = .headings
        case "boldText": self = .boldText
        case "italicText": self = .italicText
        case "underlineText": self = .underlineText
        case "misspelledWords": self = .misspelledWords
        case "images": self = .images
        case "textFields": self = .textFields
        case "tables": self = .tables
        case "lists": self = .lists
        case "landmarks": self = .landmarks
        default: return nil
        }
    }
}

// MARK: - AccessibilityCustomContentKey

extension AccessibilityCustomContentKey: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle AccessibilityCustomContentKey("label") constructor
        if case .call(let functionCall) = syntax,
           functionCall.isInitializerCall(for: "AccessibilityCustomContentKey"),
           functionCall.arguments.count == 1,
           let firstArg = functionCall.unlabeledArgument(at: 0),
           let stringValue = String(syntax: firstArg.expression) {
            self.init(LocalizedStringKey(stringValue))
            return
        }

        // Handle string literal directly as a convenience
        if let stringValue = String(syntax: syntax) {
            self.init(LocalizedStringKey(stringValue))
            return
        }

        return nil
    }
}

// MARK: - AXCustomContent.Importance

extension AXCustomContent.Importance: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(
            allowingBases: ["AXCustomContent.Importance", "Accessibility.AXCustomContent.Importance"]
        ) else {
            return nil
        }

        switch name {
        case "default": self = .default
        case "high": self = .high
        default: return nil
        }
    }
}

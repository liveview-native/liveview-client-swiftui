import SwiftUI

extension Font: SyntaxConvertible {
    private static let chainedModifierNames: Set<String> = [
        "italic", "bold", "weight", "width", "leading", "monospacedDigit",
        "monospaced", "smallCaps", "lowercaseSmallCaps", "uppercaseSmallCaps",
        "pointSize", "scaled",
    ]

    public init?(syntax: ModifierExpr) {
        // Iteratively peel chained font modifier calls (.body.bold().italic())
        var pendingModifiers: [(name: String, arguments: [ModifierArgument])] = []
        var current: ModifierExpr = syntax

        while case .call(let call) = current,
              case .member(let base?, let methodName) = call.callee,
              Self.chainedModifierNames.contains(methodName) {
            pendingModifiers.append((name: methodName, arguments: call.arguments))
            current = base
        }

        guard var font = Self.parseBaseFont(current) else {
            return nil
        }

        for item in pendingModifiers.reversed() {
            guard let modified = Self.applyModifier(to: font, modifier: item.name, arguments: item.arguments) else {
                return nil
            }
            font = modified
        }

        self = font
    }

    private static func parseBaseFont(_ syntax: ModifierExpr) -> Font? {
        // Handle member access expressions (e.g., .body, Font.title, SwiftUI.Font.body)
        if let fontName = syntax.memberName(allowingBase: "Font") {
            switch fontName {
            case "largeTitle": return .largeTitle
            case "title": return .title
            case "title2": return .title2
            case "title3": return .title3
            case "headline": return .headline
            case "subheadline": return .subheadline
            case "body": return .body
            case "callout": return .callout
            case "footnote": return .footnote
            case "caption": return .caption
            case "caption2": return .caption2
            case "default":
                if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                    return .default
                } else {
                    return .body
                }
            default:
                return nil
            }
        }

        // Handle factory function calls: Font.system(...), .system(...), Font.custom(...), .custom(...)
        if case .call(let call) = syntax,
           let name = call.callee.memberName(allowingBase: "Font") {
            let args = call.arguments

            switch name {
            case "system":
                guard let firstArg = args.first else { return nil }

                // Font.system(_:design:weight:) with TextStyle
                if firstArg.label == nil {
                    guard let textStyle = TextStyle(syntax: firstArg.expression) else {
                        return nil
                    }
                    var design: Font.Design?
                    var seenDesign = false
                    var weight: Font.Weight?
                    var seenWeight = false

                    for arg in args.dropFirst() {
                        switch arg.label {
                        case "design":
                            guard !seenDesign else { return nil }
                            seenDesign = true
                            if arg.expression.isNil {
                                design = nil
                            } else {
                                guard let parsed = Font.Design(syntax: arg.expression) else { return nil }
                                design = parsed
                            }
                        case "weight":
                            guard !seenWeight else { return nil }
                            seenWeight = true
                            if arg.expression.isNil {
                                weight = nil
                            } else {
                                guard let parsed = Font.Weight(syntax: arg.expression) else { return nil }
                                weight = parsed
                            }
                        default:
                            return nil
                        }
                    }

                    return .system(textStyle, design: design, weight: weight)
                }

                // Font.system(size:weight:design:)
                var size: CGFloat?
                var weight: Font.Weight?
                var seenWeight = false
                var design: Font.Design?
                var seenDesign = false

                for arg in args {
                    switch arg.label {
                    case "size":
                        guard size == nil,
                              let parsed = CGFloat(positiveFiniteSyntax: arg.expression) else { return nil }
                        size = parsed
                    case "weight":
                        guard !seenWeight else { return nil }
                        seenWeight = true
                        if arg.expression.isNil {
                            weight = nil
                        } else {
                            guard let parsed = Font.Weight(syntax: arg.expression) else { return nil }
                            weight = parsed
                        }
                    case "design":
                        guard !seenDesign else { return nil }
                        seenDesign = true
                        if arg.expression.isNil {
                            design = nil
                        } else {
                            guard let parsed = Font.Design(syntax: arg.expression) else { return nil }
                            design = parsed
                        }
                    default:
                        return nil
                    }
                }

                guard let s = size else { return nil }
                return .system(size: s, weight: weight, design: design)

            case "custom":
                var fontName: String?
                var size: CGFloat?
                var fixedSize: CGFloat?
                var relativeTo: Font.TextStyle?

                for (index, arg) in args.enumerated() {
                    let label = arg.label

                    if label == nil, index == 0, fontName == nil {
                        guard let parsed = String(syntax: arg.expression) else { return nil }
                        fontName = parsed
                    } else {
                        switch label {
                        case "size":
                            guard size == nil,
                                  let parsed = CGFloat(positiveFiniteSyntax: arg.expression) else { return nil }
                            size = parsed
                        case "fixedSize":
                            guard fixedSize == nil,
                                  let parsed = CGFloat(positiveFiniteSyntax: arg.expression) else { return nil }
                            fixedSize = parsed
                        case "relativeTo":
                            guard relativeTo == nil,
                                  let parsed = TextStyle(syntax: arg.expression) else { return nil }
                            relativeTo = parsed
                        default:
                            return nil
                        }
                    }
                }

                guard let resolvedName = fontName else { return nil }

                if let fixed = fixedSize {
                    guard size == nil, relativeTo == nil else { return nil }
                    return .custom(resolvedName, fixedSize: fixed)
                } else if let s = size {
                    if let relative = relativeTo {
                        return .custom(resolvedName, size: s, relativeTo: relative)
                    } else {
                        return .custom(resolvedName, size: s)
                    }
                }

                return nil

            default:
                return nil
            }
        }

        return nil
    }

    private static func applyModifier(to font: Font, modifier: String, arguments: [ModifierArgument]) -> Font? {
        switch modifier {
        case "italic":
            if arguments.isEmpty {
                return font.italic()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.italic(isActive)
            }
            return isActive ? font.italic() : font

        case "bold":
            if arguments.isEmpty {
                return font.bold()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.bold(isActive)
            }
            return isActive ? font.bold() : font

        case "weight":
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let weight = Font.Weight(syntax: arg.expression) else {
                return nil
            }
            return font.weight(weight)

        case "width":
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let width = Font.Width(syntax: arg.expression) else {
                return nil
            }
            return font.width(width)

        case "leading":
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let leading = Font.Leading(syntax: arg.expression) else {
                return nil
            }
            return font.leading(leading)

        case "monospacedDigit":
            guard arguments.isEmpty else { return nil }
            return font.monospacedDigit()

        case "monospaced":
            if arguments.isEmpty {
                return font.monospaced()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.monospaced(isActive)
            }
            return isActive ? font.monospaced() : font

        case "smallCaps":
            if arguments.isEmpty {
                return font.smallCaps()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.smallCaps(isActive)
            }
            return isActive ? font.smallCaps() : font

        case "lowercaseSmallCaps":
            if arguments.isEmpty {
                return font.lowercaseSmallCaps()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.lowercaseSmallCaps(isActive)
            }
            return isActive ? font.lowercaseSmallCaps() : font

        case "uppercaseSmallCaps":
            if arguments.isEmpty {
                return font.uppercaseSmallCaps()
            }
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let isActive = Bool(syntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.uppercaseSmallCaps(isActive)
            }
            return isActive ? font.uppercaseSmallCaps() : font

        case "pointSize":
            guard arguments.count == 1,
                  let arg = arguments.first,
                  arg.label == nil,
                  let size = CGFloat(positiveFiniteSyntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.pointSize(size)
            }
            return nil

        case "scaled":
            guard arguments.count == 1,
                  let arg = arguments.first,
                  (arg.label == nil || arg.label == "by"),
                  let factor = CGFloat(positiveFiniteSyntax: arg.expression) else {
                return nil
            }
            if #available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, visionOS 26.0, *) {
                return font.scaled(by: factor)
            }
            return nil

        default:
            return nil
        }
    }
}

// Font.TextStyle parser
extension Font.TextStyle: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Font.TextStyle") else {
            return nil
        }
        switch name {
        case "largeTitle": self = .largeTitle
        case "title": self = .title
        case "title2": self = .title2
        case "title3": self = .title3
        case "headline": self = .headline
        case "subheadline": self = .subheadline
        case "body": self = .body
        case "callout": self = .callout
        case "footnote": self = .footnote
        case "caption": self = .caption
        case "caption2": self = .caption2
        default: return nil
        }
    }
}

// Font.Weight parser
extension Font.Weight: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Font.Weight") else {
            return nil
        }
        switch name {
        case "ultraLight": self = .ultraLight
        case "thin": self = .thin
        case "light": self = .light
        case "regular": self = .regular
        case "medium": self = .medium
        case "semibold": self = .semibold
        case "bold": self = .bold
        case "heavy": self = .heavy
        case "black": self = .black
        default: return nil
        }
    }
}

// Font.Width parser
extension Font.Width: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        // Handle member access (.compressed, .condensed, Font.Width.expanded, etc.)
        if let name = syntax.memberName(allowingBase: "Font.Width") {
            switch name {
            case "compressed": self = .compressed
            case "condensed": self = .condensed
            case "standard": self = .standard
            case "expanded": self = .expanded
            default: return nil
            }
            return
        }

        // Handle Font.Width(_:) / Width(_:) / .init(_:)
        if case .call(let call) = syntax {
            guard call.isInitializerCall(for: ["Font.Width", "Width"]),
                  call.arguments.count == 1,
                  let firstArg = call.unlabeledArgument(at: 0),
                  let value = CGFloat(finiteSyntax: firstArg.expression) else {
                return nil
            }
            self.init(value)
            return
        }

        return nil
    }
}

// Font.Design parser
extension Font.Design: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Font.Design") else {
            return nil
        }
        switch name {
        case "default": self = .default
        case "serif": self = .serif
        case "rounded": self = .rounded
        case "monospaced": self = .monospaced
        default: return nil
        }
    }
}

// Font.Leading parser
extension Font.Leading: SyntaxConvertible {
    public init?(syntax: ModifierExpr) {
        guard let name = syntax.memberName(allowingBase: "Font.Leading") else {
            return nil
        }
        switch name {
        case "standard": self = .standard
        case "tight": self = .tight
        case "loose": self = .loose
        default: return nil
        }
    }
}

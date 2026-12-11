import SwiftUI

/// Applies standard SwiftUI system fonts or reactive CSS `@font-face`-backed custom fonts.
public enum FontModifier: @unchecked Sendable {
    case font(SwiftUICore.Font?)
    case custom(FyreCustomFontDescriptor)
}

extension FontModifier: RuntimeViewModifier {
    public static var baseName: String { "font" }

    public init(syntax: ModifierCall) throws {
        var errors: [Error] = []
        do {
            try syntax.validateArguments(allowedLabels: [], maxUnlabeled: 1, modifier: "FontModifier")
            guard syntax.arguments.count == 1 else {
                throw ModifierParseError.unexpectedArgumentCount(modifier: "FontModifier", expected: [1], found: syntax.arguments.count)
            }
            if let arg = syntax.unlabeledArgument(at: 0),
               !arg.expression.isNil,
               let customDescriptor = FyreCustomFontDescriptor(syntax: arg.expression) {
                self = .custom(customDescriptor)
                return
            }
            let value0: SwiftUICore.Font? = try syntax.parseOptionalUnlabeledArgument(at: 0, name: "font", modifier: "FontModifier")
            self = .font(value0)
            return
        } catch {
            errors.append(error)
        }
        throw ModifierParseError.noMatchingVariant(modifier: "FontModifier", errors: errors)
    }

    @ViewBuilder
    public func body(content _content: Content) -> some View {
        switch self {
        case .font(let value0):
            _content.font(value0)
        case .custom(let descriptor):
            CustomFontModifierBody(descriptor: descriptor, content: _content)
        }
    }
}

private struct CustomFontModifierBody<Content: View>: View {
    let descriptor: FyreCustomFontDescriptor
    let content: Content

    @Environment(FyreEngine.self) private var engine: FyreEngine?
    @Environment(\.fyreContext) private var fyreContext

    private var activeFontRegistry: FyreFontRegistry? {
        engine?.fontRegistry ?? fyreContext.engine?.fontRegistry ?? fyreContext.session?.engine.fontRegistry
    }

    var body: some View {
        let registry = activeFontRegistry
        // Subscribes ONLY to this family's @Observable slot so remote font registration swaps live.
        let _ = registry?.revision(for: descriptor.family)
        let resolved = descriptor.resolvedFont(using: registry)
        content
            .font(resolved.font)
            .opacity(resolved.shouldHideForBlockDisplay ? 0 : 1)
    }
}

extension FontModifier: RuntimeTextModifier {
    public func textBody(content: SwiftUI.Text) -> SwiftUI.Text {
        textBody(content: content, fontRegistry: nil).text
    }

    public func textBody(
        content: SwiftUI.Text,
        fontRegistry: FyreFontRegistry?
    ) -> (text: SwiftUI.Text, shouldHideForBlockDisplay: Bool) {
        switch self {
        case .font(let value0):
            return (content.font(value0), false)
        case .custom(let descriptor):
            let _ = fontRegistry?.revision(for: descriptor.family)
            let resolved = descriptor.resolvedFont(using: fontRegistry)
            return (content.font(resolved.font), resolved.shouldHideForBlockDisplay)
        }
    }
}

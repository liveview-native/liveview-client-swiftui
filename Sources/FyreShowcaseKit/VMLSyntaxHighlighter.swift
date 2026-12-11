import Foundation
import SwiftUI

/// Fast, zero-dependency O(N) syntax highlighter for SwiftUI VML markup and embedded
/// SwiftUI `style="..."` modifier chains, with adaptive Light and Dark Mode palettes.
public enum VMLSyntaxHighlighter {
    private struct Palette {
        let punctuation: Color
        let tagName: Color
        let attrName: Color
        let attrValue: Color
        let entity: Color
        let comment: Color
        let text: Color
        let modFunction: Color
        let modMember: Color
        let modLabel: Color
        let modNumber: Color
        let modKeyword: Color
        let modString: Color

        static func forScheme(_ scheme: ColorScheme) -> Palette {
            if scheme == .dark {
                return Palette(
                    punctuation: Color(red: 0.56, green: 0.61, blue: 0.69),
                    tagName: Color(red: 0.38, green: 0.78, blue: 0.99),
                    attrName: Color(red: 0.82, green: 0.66, blue: 1.00),
                    attrValue: Color(red: 0.50, green: 0.90, blue: 0.55),
                    entity: Color(red: 1.00, green: 0.65, blue: 0.34),
                    comment: Color(red: 0.52, green: 0.56, blue: 0.62),
                    text: Color(red: 0.93, green: 0.95, blue: 0.98),
                    modFunction: Color(red: 1.00, green: 0.49, blue: 0.45),
                    modMember: Color(red: 0.48, green: 0.76, blue: 1.00),
                    modLabel: Color(red: 0.82, green: 0.66, blue: 1.00),
                    modNumber: Color(red: 1.00, green: 0.76, blue: 0.40),
                    modKeyword: Color(red: 1.00, green: 0.55, blue: 0.72),
                    modString: Color(red: 0.50, green: 0.90, blue: 0.55)
                )
            } else {
                return Palette(
                    punctuation: Color(red: 0.40, green: 0.44, blue: 0.50),
                    tagName: Color(red: 0.02, green: 0.36, blue: 0.77),
                    attrName: Color(red: 0.44, green: 0.24, blue: 0.76),
                    attrValue: Color(red: 0.07, green: 0.44, blue: 0.19),
                    entity: Color(red: 0.72, green: 0.33, blue: 0.00),
                    comment: Color(red: 0.44, green: 0.48, blue: 0.54),
                    text: Color(red: 0.11, green: 0.13, blue: 0.16),
                    modFunction: Color(red: 0.78, green: 0.13, blue: 0.18),
                    modMember: Color(red: 0.02, green: 0.32, blue: 0.68),
                    modLabel: Color(red: 0.44, green: 0.24, blue: 0.76),
                    modNumber: Color(red: 0.64, green: 0.25, blue: 0.00),
                    modKeyword: Color(red: 0.74, green: 0.11, blue: 0.47),
                    modString: Color(red: 0.07, green: 0.44, blue: 0.19)
                )
            }
        }
    }

    /// Highlights a VML snippet into a SwiftUI `AttributedString`, preserving every character
    /// identically (`String(result.characters) == source`).
    public static func highlight(_ source: String, colorScheme: ColorScheme) -> AttributedString {
        guard !source.isEmpty else { return AttributedString() }

        let palette = Palette.forScheme(colorScheme)
        let chars = Array(source)
        let count = chars.count
        var result = AttributedString()
        var i = 0

        func appendSlice(_ start: Int, _ end: Int, color: Color, bold: Bool = false) {
            guard start < end else { return }
            var piece = AttributedString(String(chars[start..<end]))
            piece.foregroundColor = color
            if bold {
                piece.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(piece)
        }

        while i < count {
            // XML Comment <!-- ... -->
            if i + 3 < count,
               chars[i] == "<", chars[i + 1] == "!", chars[i + 2] == "-", chars[i + 3] == "-" {
                let start = i
                i += 4
                while i + 2 < count {
                    if chars[i] == "-", chars[i + 1] == "-", chars[i + 2] == ">" {
                        i += 3
                        break
                    }
                    i += 1
                }
                if i < count && (i - start < 7 || !(chars[i - 3] == "-" && chars[i - 2] == "-" && chars[i - 1] == ">")) {
                    i = count
                }
                appendSlice(start, i, color: palette.comment)
                continue
            }

            // XML Opening / Closing / Self-Closing Tag
            if chars[i] == "<" {
                let tagPunctStart = i
                i += 1
                if i < count && (chars[i] == "/" || chars[i] == "?" || chars[i] == "!") {
                    i += 1
                }
                appendSlice(tagPunctStart, i, color: palette.punctuation)

                // Tag Name
                let nameStart = i
                while i < count && isTagNameChar(chars[i]) {
                    i += 1
                }
                appendSlice(nameStart, i, color: palette.tagName, bold: true)

                // Attributes inside tag until '>'
                while i < count && chars[i] != ">" {
                    // Whitespace
                    let wsStart = i
                    while i < count && chars[i].isWhitespace {
                        i += 1
                    }
                    appendSlice(wsStart, i, color: palette.text)
                    guard i < count else { break }

                    // Self-closing '/>' or end '>'
                    if chars[i] == "/" || chars[i] == "?" {
                        let slashStart = i
                        i += 1
                        if i < count && chars[i] == ">" {
                            i += 1
                            appendSlice(slashStart, i, color: palette.punctuation)
                            break
                        }
                        appendSlice(slashStart, i, color: palette.punctuation)
                        continue
                    }
                    if chars[i] == ">" {
                        break
                    }

                    // Attribute Name
                    let attrStart = i
                    while i < count && isAttrNameChar(chars[i]) {
                        i += 1
                    }
                    let attrName = String(chars[attrStart..<i])
                    if attrStart < i {
                        appendSlice(attrStart, i, color: palette.attrName)
                    } else {
                        // Unexpected punctuation inside tag — advance safely by 1 character
                        appendSlice(i, i + 1, color: palette.punctuation)
                        i += 1
                        continue
                    }

                    // Optional spaces before '='
                    let preEq = i
                    while i < count && chars[i].isWhitespace {
                        i += 1
                    }
                    appendSlice(preEq, i, color: palette.text)

                    guard i < count && chars[i] == "=" else { continue }
                    appendSlice(i, i + 1, color: palette.punctuation)
                    i += 1

                    let postEq = i
                    while i < count && chars[i].isWhitespace {
                        i += 1
                    }
                    appendSlice(postEq, i, color: palette.text)

                    guard i < count && (chars[i] == "\"" || chars[i] == "'") else { continue }
                    let quote = chars[i]
                    appendSlice(i, i + 1, color: palette.punctuation)
                    i += 1

                    let valStart = i
                    while i < count && chars[i] != quote {
                        i += 1
                    }
                    let valEnd = i

                    if attrName == "style" || attrName == "modifiers" {
                        appendHighlightedStyleValue(chars: chars, start: valStart, end: valEnd, palette: palette, into: &result)
                    } else {
                        appendTextWithEntities(chars: chars, start: valStart, end: valEnd, baseColor: palette.attrValue, entityColor: palette.entity, into: &result)
                    }

                    if i < count && chars[i] == quote {
                        appendSlice(i, i + 1, color: palette.punctuation)
                        i += 1
                    }
                }

                if i < count && chars[i] == ">" {
                    appendSlice(i, i + 1, color: palette.punctuation)
                    i += 1
                }
                continue
            }

            // Text content between tags (highlighting XML entities like &amp;)
            let textStart = i
            while i < count && chars[i] != "<" {
                i += 1
            }
            appendTextWithEntities(chars: chars, start: textStart, end: i, baseColor: palette.text, entityColor: palette.entity, into: &result)
        }

        return result
    }

    // MARK: - Embedded SwiftUI Modifier Chain Highlighter

    private static func appendHighlightedStyleValue(
        chars: [Character],
        start: Int,
        end: Int,
        palette: Palette,
        into result: inout AttributedString
    ) {
        var i = start

        func append(_ s: Int, _ e: Int, color: Color, bold: Bool = false) {
            guard s < e else { return }
            var piece = AttributedString(String(chars[s..<e]))
            piece.foregroundColor = color
            if bold {
                piece.inlinePresentationIntent = .stronglyEmphasized
            }
            result.append(piece)
        }

        while i < end {
            let ch = chars[i]

            // XML entity inside style attribute (e.g. &quot;)
            if ch == "&", let semi = findEntityEnd(chars: chars, from: i, limit: end) {
                append(i, semi + 1, color: palette.entity)
                i = semi + 1
                continue
            }

            // Inner string literal inside style='...("text")'
            if ch == "\"" || ch == "'" {
                let sStart = i
                i += 1
                while i < end {
                    if chars[i] == "\\", i + 1 < end {
                        i += 2
                        continue
                    }
                    if chars[i] == ch {
                        i += 1
                        break
                    }
                    i += 1
                }
                append(sStart, i, color: palette.modString)
                continue
            }

            // Reactive $binding identifier (e.g. $crownValue)
            if ch == "$", i + 1 < end, isIdentStart(chars[i + 1]) {
                let bStart = i
                i += 1
                while i < end && isIdentContinue(chars[i]) {
                    i += 1
                }
                append(bStart, i, color: palette.modKeyword, bold: true)
                continue
            }

            // Numeric literal (including leading '-' before digit)
            if ch.isNumber || (ch == "-" && i + 1 < end && chars[i + 1].isNumber) {
                let nStart = i
                i += 1
                while i < end && (chars[i].isNumber || chars[i] == ".") {
                    i += 1
                }
                append(nStart, i, color: palette.modNumber)
                continue
            }

            // Leading dot member or chained modifier call: `.spring`, `.padding(...)`, `.blue`
            if ch == ".", i + 1 < end, isIdentStart(chars[i + 1]) {
                let dotIndex = i
                i += 1
                let idStart = i
                while i < end && isIdentContinue(chars[i]) {
                    i += 1
                }
                let nextNonSpace = skipSpaces(chars: chars, from: i, limit: end)
                let isCall = nextNonSpace < end && chars[nextNonSpace] == "("
                let prevNonSpace = previousNonSpace(chars: chars, before: dotIndex, start: start)
                let isChainedModifier = isCall && (prevNonSpace == nil || chars[prevNonSpace!] == ")")
                if isChainedModifier {
                    append(dotIndex, dotIndex + 1, color: palette.punctuation)
                    append(idStart, i, color: palette.modFunction)
                } else {
                    append(dotIndex, i, color: palette.modMember)
                }
                continue
            }

            // Identifiers: top-level modifier call (`padding(...)`), parameter label (`duration:`),
            // keyword (`true`, `false`, `nil`), or type name (`Font`, `Color`)
            if isIdentStart(ch) {
                let idStart = i
                while i < end && isIdentContinue(chars[i]) {
                    i += 1
                }
                let word = String(chars[idStart..<i])
                let nextNonSpace = skipSpaces(chars: chars, from: i, limit: end)

                if word == "true" || word == "false" || word == "nil" {
                    append(idStart, i, color: palette.modKeyword, bold: true)
                } else if nextNonSpace < end && chars[nextNonSpace] == ":" {
                    append(idStart, i, color: palette.modLabel)
                } else if nextNonSpace < end && chars[nextNonSpace] == "(" {
                    let isType = word.first?.isUppercase == true
                    append(idStart, i, color: isType ? palette.tagName : palette.modFunction)
                } else if word.first?.isUppercase == true {
                    append(idStart, i, color: palette.tagName)
                } else {
                    append(idStart, i, color: palette.modMember)
                }
                continue
            }

            // Punctuation & whitespace
            append(i, i + 1, color: palette.punctuation)
            i += 1
        }
    }

    private static func appendTextWithEntities(
        chars: [Character],
        start: Int,
        end: Int,
        baseColor: Color,
        entityColor: Color,
        into result: inout AttributedString
    ) {
        var i = start
        var plainStart = start
        while i < end {
            if chars[i] == "&", let semi = findEntityEnd(chars: chars, from: i, limit: end) {
                if plainStart < i {
                    var plain = AttributedString(String(chars[plainStart..<i]))
                    plain.foregroundColor = baseColor
                    result.append(plain)
                }
                var ent = AttributedString(String(chars[i...semi]))
                ent.foregroundColor = entityColor
                result.append(ent)
                i = semi + 1
                plainStart = i
            } else {
                i += 1
            }
        }
        if plainStart < end {
            var plain = AttributedString(String(chars[plainStart..<end]))
            plain.foregroundColor = baseColor
            result.append(plain)
        }
    }

    private static func findEntityEnd(chars: [Character], from ampIndex: Int, limit: Int) -> Int? {
        let maxScan = min(limit, ampIndex + 12)
        var j = ampIndex + 1
        while j < maxScan {
            if chars[j] == ";" {
                return j > ampIndex + 1 ? j : nil
            }
            if !(chars[j].isLetter || chars[j].isNumber || chars[j] == "#") {
                return nil
            }
            j += 1
        }
        return nil
    }

    private static func isTagNameChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == ":" || ch == "."
    }

    private static func isAttrNameChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == ":" || ch == "."
    }

    private static func isIdentStart(_ ch: Character) -> Bool {
        ch.isLetter || ch == "_"
    }

    private static func isIdentContinue(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }

    private static func skipSpaces(chars: [Character], from index: Int, limit: Int) -> Int {
        var i = index
        while i < limit && chars[i].isWhitespace {
            i += 1
        }
        return i
    }

    private static func previousNonSpace(chars: [Character], before index: Int, start: Int) -> Int? {
        var i = index - 1
        while i >= start {
            if !chars[i].isWhitespace {
                return i
            }
            i -= 1
        }
        return nil
    }
}

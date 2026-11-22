import SwiftUI

public enum MarkdownTableAlignment: Equatable {
    case leading
    case center
    case trailing

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .topLeading
        case .center: return .top
        case .trailing: return .topTrailing
        }
    }
}

public enum MarkdownBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case code(language: String, code: String)
    case thematicBreak
    case blockquote(String)
    case listItem(ordered: Bool, marker: String, indent: Int, text: String)
    case table(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
}

public enum MarkdownBlockParser {
    public static func parse(_ content: String) -> [MarkdownBlock] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraphLines: [String] = []

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n")
            if !joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphLines.removeAll()
        }

        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 1. Fenced code block (``` or ~~~)
            if let fence = parseFenceStart(trimmed) {
                flushParagraph()
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    let innerTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if isFenceEnd(innerTrimmed, marker: fence.marker, minLength: fence.length) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(
                    language: fence.language.isEmpty ? "code" : fence.language,
                    code: codeLines.joined(separator: "\n")
                ))
                continue
            }

            // 2. Blank line
            if trimmed.isEmpty {
                flushParagraph()
                i += 1
                continue
            }

            // 3. Thematic break (---, ***, ___)
            if isThematicBreak(trimmed) {
                flushParagraph()
                blocks.append(.thematicBreak)
                i += 1
                continue
            }

            // 4. ATX Heading (# ... ######)
            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            // 5. GFM Table (header + separator row)
            if line.contains("|"), i + 1 < lines.count,
               let alignments = parseTableSeparator(lines[i + 1]) {
                let headers = splitTableRow(line)
                if !headers.isEmpty {
                    flushParagraph()
                    let colCount = max(headers.count, alignments.count)
                    let paddedHeaders = padRow(headers, to: colCount)
                    let paddedAlignments = alignments + Array(
                        repeating: MarkdownTableAlignment.leading,
                        count: max(0, colCount - alignments.count)
                    )
                    var rows: [[String]] = []
                    i += 2
                    while i < lines.count {
                        let rowLine = lines[i]
                        let rowTrimmed = rowLine.trimmingCharacters(in: .whitespaces)
                        if rowTrimmed.isEmpty ||
                            !rowLine.contains("|") ||
                            parseFenceStart(rowTrimmed) != nil ||
                            parseHeading(rowTrimmed) != nil ||
                            isThematicBreak(rowTrimmed) {
                            break
                        }
                        rows.append(padRow(splitTableRow(rowLine), to: colCount))
                        i += 1
                    }
                    blocks.append(.table(headers: paddedHeaders, alignments: paddedAlignments, rows: rows))
                    continue
                }
            }

            // 6. Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoteLines: [String] = []
                while i < lines.count {
                    let qTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    guard qTrimmed.hasPrefix(">") else { break }
                    var stripped = String(qTrimmed.dropFirst())
                    if stripped.hasPrefix(" ") {
                        stripped = String(stripped.dropFirst())
                    }
                    quoteLines.append(stripped)
                    i += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // 7. Unordered / Ordered list item
            if let listItem = parseListItem(line) {
                flushParagraph()
                blocks.append(.listItem(
                    ordered: listItem.ordered,
                    marker: listItem.marker,
                    indent: listItem.indent,
                    text: listItem.text
                ))
                i += 1
                continue
            }

            // 8. Normal paragraph text
            paragraphLines.append(line)
            i += 1
        }

        flushParagraph()
        return blocks
    }

    private static func parseFenceStart(_ trimmed: String) -> (marker: Character, length: Int, language: String)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let count = trimmed.prefix(while: { $0 == first }).count
        guard count >= 3 else { return nil }
        let rest = String(trimmed.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        // Backtick info string cannot contain backticks
        if first == "`", rest.contains("`") { return nil }
        let lang = rest.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return (first, count, lang)
    }

    private static func isFenceEnd(_ trimmed: String, marker: Character, minLength: Int) -> Bool {
        guard let first = trimmed.first, first == marker else { return false }
        let count = trimmed.prefix(while: { $0 == marker }).count
        guard count >= minLength else { return false }
        return trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let noSpaces = trimmed.filter { !$0.isWhitespace }
        guard noSpaces.count >= 3, let first = noSpaces.first,
              first == "-" || first == "*" || first == "_" else {
            return false
        }
        return noSpaces.allSatisfy { $0 == first }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" })
        let level = hashes.count
        guard (1...6).contains(level) else { return nil }
        let afterHashes = trimmed.dropFirst(level)
        guard afterHashes.first == " " || afterHashes.first == "\t" else { return nil }
        var text = String(afterHashes).trimmingCharacters(in: .whitespaces)
        // Strip optional closing ###
        while text.hasSuffix("#") {
            let withoutLast = text.dropLast()
            if withoutLast.isEmpty || withoutLast.last == " " || withoutLast.last == "#" {
                text = String(withoutLast).trimmingCharacters(in: .whitespaces)
            } else {
                break
            }
        }
        guard !text.isEmpty else { return nil }
        return (level, text)
    }

    private static func parseTableSeparator(_ line: String) -> [MarkdownTableAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-") else { return nil }
        let rawCells = splitTableRow(trimmed)
        guard !rawCells.isEmpty else { return nil }
        // Require at least a pipe or multiple columns to avoid mistaking `---` for a table
        guard trimmed.contains("|") else { return nil }

        var alignments: [MarkdownTableAlignment] = []
        for cell in rawCells {
            let c = cell.trimmingCharacters(in: .whitespaces)
            guard !c.isEmpty else { return nil }
            let leftColon = c.hasPrefix(":")
            let rightColon = c.hasSuffix(":")
            var core = c
            if leftColon { core = String(core.dropFirst()) }
            if rightColon { core = String(core.dropLast()) }
            guard core.count >= 1, core.allSatisfy({ $0 == "-" }) else { return nil }

            if leftColon && rightColon {
                alignments.append(.center)
            } else if rightColon {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|"), !s.hasSuffix("\\|") { s.removeLast() }

        var cells: [String] = []
        var current = ""
        var escaping = false
        for ch in s {
            if escaping {
                if ch == "|" {
                    current.append("|")
                } else {
                    current.append("\\")
                    current.append(ch)
                }
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        if escaping { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func padRow(_ row: [String], to count: Int) -> [String] {
        if row.count >= count {
            return Array(row.prefix(count))
        }
        return row + Array(repeating: "", count: count - row.count)
    }

    private static func parseListItem(_ line: String) -> (ordered: Bool, marker: String, indent: Int, text: String)? {
        let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" })
        let indent = leadingSpaces.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        let rest = String(line.dropFirst(leadingSpaces.count))

        // Unordered: -, *, + followed by space
        if let first = rest.first, (first == "-" || first == "*" || first == "+"),
           rest.dropFirst().first == " " {
            let text = String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return (false, "•", min(indent, 4), text)
        }

        // Ordered: digits followed by . or ) and space
        let digits = rest.prefix(while: { $0.isNumber })
        if !digits.isEmpty {
            let afterDigits = rest.dropFirst(digits.count)
            if let sep = afterDigits.first, (sep == "." || sep == ")"),
               afterDigits.dropFirst().first == " " {
                let text = String(afterDigits.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                return (true, "\(digits).", min(indent, 4), text)
            }
        }
        return nil
    }
}

// MARK: - Inline & Block SwiftUI Renderers

func inlineMarkdownText(_ raw: String) -> Text {
    let cleaned = raw
        .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
    let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    if var attr = try? AttributedString(markdown: cleaned, options: options) {
        for run in attr.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attr[run.range].font = OpenCodeTheme.Typography.mono
                attr[run.range].backgroundColor = Color.white.opacity(0.09)
            }
        }
        return Text(attr)
    }
    return Text(cleaned)
}

struct MarkdownBlocksView: View {
    let content: String

    var body: some View {
        let blocks = MarkdownBlockParser.parse(content)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let text):
            inlineMarkdownText(text)
                .font(OpenCodeTheme.Typography.body)
                .foregroundStyle(Color.white.opacity(0.92))
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

        case .heading(let level, let text):
            inlineMarkdownText(text)
                .font(headingFont(for: level))
                .foregroundStyle(Color.white.opacity(0.97))
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(.top, level <= 2 ? 4 : 2)

        case .code(let lang, let code):
            NativeCodeBlockView(language: lang, code: code)

        case .thematicBreak:
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(height: 1)
                .padding(.vertical, 4)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 2.5)
                inlineMarkdownText(text)
                    .font(OpenCodeTheme.Typography.body)
                    .foregroundStyle(Color.white.opacity(0.78))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)

        case .listItem(_, let marker, let indent, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                    .font(OpenCodeTheme.Typography.body)
                    .foregroundStyle(Color.white.opacity(0.58))
                    .frame(minWidth: 14, alignment: .trailing)
                inlineMarkdownText(text)
                    .font(OpenCodeTheme.Typography.body)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineSpacing(3.5)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(indent) * 14)

        case .table(let headers, let alignments, let rows):
            MarkdownTableView(headers: headers, alignments: alignments, rows: rows)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: return .system(size: 16, weight: .bold)
        case 2: return .system(size: 14.5, weight: .bold)
        case 3: return .system(size: 13.5, weight: .semibold)
        default: return .system(size: 12.5, weight: .semibold)
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let alignments: [MarkdownTableAlignment]
    let rows: [[String]]

    private var columnWidths: [CGFloat] {
        let colCount = headers.count
        guard colCount > 0 else { return [] }

        var widths: [CGFloat] = (0..<colCount).map { col in
            var maxScore: CGFloat = estimatedLineWidth(headers[col])
            for row in rows where col < row.count {
                for line in row[col]
                    .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
                    .components(separatedBy: "\n") {
                    maxScore = max(maxScore, estimatedLineWidth(line))
                }
            }
            return min(215, max(78, maxScore + 22))
        }

        let total = widths.reduce(0, +)
        let targetMax: CGFloat = 468
        if total < targetMax, colCount <= 3 {
            let extra = (targetMax - total) / CGFloat(colCount)
            widths = widths.map { min(230, $0 + extra) }
        }
        return widths
    }

    private func estimatedLineWidth(_ text: String) -> CGFloat {
        var score: CGFloat = 0
        for scalar in text.unicodeScalars {
            // CJK / fullwidth characters take roughly twice the width of ASCII
            score += scalar.value > 0x2E7F ? 12.0 : 6.8
        }
        return score
    }

    var body: some View {
        let widths = columnWidths
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                // Header row
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { colIdx, cell in
                        let align = colIdx < alignments.count ? alignments[colIdx] : .leading
                        let w = colIdx < widths.count ? widths[colIdx] : 140
                        inlineMarkdownText(cell)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .lineSpacing(2.5)
                            .multilineTextAlignment(align.textAlignment)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(width: w, alignment: align.frameAlignment)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .background {
                    Rectangle().fill(Color.white.opacity(0.07))
                }

                // Body rows
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 0.8)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                            let align = colIdx < alignments.count ? alignments[colIdx] : .leading
                            let w = colIdx < widths.count ? widths[colIdx] : 140
                            inlineMarkdownText(cell)
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.86))
                                .lineSpacing(2.5)
                                .multilineTextAlignment(align.textAlignment)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .frame(width: w, alignment: align.frameAlignment)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .background {
                        if rowIdx % 2 == 1 {
                            Rectangle().fill(Color.white.opacity(0.03))
                        }
                    }
                }
            }
            .background {
                Rectangle().fill(Color.white.opacity(0.025))
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
            )
        }
        .padding(.vertical, 2)
    }
}

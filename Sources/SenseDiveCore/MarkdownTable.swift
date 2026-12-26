import Foundation
import TurkishSpeechText

/// Turns Markdown tables into one spoken line for each row: "Şehir: İzmir, Nüfus: 4,5 milyon".
/// Only a separator row such as |---|---| makes a table, so other text with "|" stays as it is.
enum MarkdownTable {
    /// Ends a row until the remaining line breaks are gone. A period would turn "5" into "fifth" in Turkish.
    static let rowEnd = "\u{E000}"

    private typealias Edit = (range: Range<Int>, text: String)
    private static let cell = #"(?:\\\||[^|\r\n])*"#
    /// A separator with pipes at both ends, which can also stand in the middle of a line.
    private static let inlineSeparator = #"\|(?:[ \t]*:?-{2,}:?[ \t]*\|)+"#

    /// Returns false if there is no table.
    static func rewrite(_ text: inout TrackedText) -> Bool {
        let string = text.text as NSString
        // Rows can be apart, because Skydive may submit each one as its own paragraph.
        let lines = matches(#"[^\r\n]*[^\s][^\r\n]*"#, in: string, NSRange(location: 0, length: string.length)).map(\.range)
        var edits: [Edit] = []
        var index = 0
        while index < lines.count {
            let rows = index + 1 < lines.count ? rowsBelow(index, lines, string) : nil
            if let rows {
                edits += read(header: lines[index], separator: lines[index + 1], rows: rows, string)
                index += 2 + rows.count
            } else {
                edits += inlineTables(in: lines[index], string)
                index += 1
            }
        }
        text.replace(edits)
        return !edits.isEmpty
    }

    /// The rows of a table whose header is the given line. Nil if no table begins there.
    private static func rowsBelow(_ header: Int, _ lines: [NSRange], _ string: NSString) -> [NSRange]? {
        guard isHeader(header, lines, string) else { return nil }
        var rows: [NSRange] = []
        var next = header + 2
        while next < lines.count, string.substring(with: lines[next]).contains("|"), !isHeader(next, lines, string) {
            rows.append(lines[next])
            next += 1
        }
        return rows
    }
    private static func isHeader(_ index: Int, _ lines: [NSRange], _ string: NSString) -> Bool {
        guard index + 1 < lines.count else { return false }
        let header = string.substring(with: lines[index]), separator = string.substring(with: lines[index + 1])
        return header.contains("|") && separator.contains("|") && separator.contains("-")
            && separator.range(of: #"^\s*\|?(?:\s*:?-+:?\s*\|)*\s*(?::?-+:?\s*)?$"#, options: .regularExpression) != nil
            && cells(header).count == cells(separator).count
    }

    /// "Tek paragraf" can put a whole table on one line. The separator then tells how many cells a row has.
    private static func inlineTables(in line: NSRange, _ string: NSString) -> [Edit] {
        var edits: [Edit] = []
        var done = line.location
        for separator in matches(inlineSeparator, in: string, line).map(\.range) where separator.location >= done {
            let columns = cells(string.substring(with: separator)).count
            let row = #"\|(?:"# + cell + #"\|){\#(columns)}"#
            let before = NSRange(location: done, length: separator.location - done)
            guard let header = firstMatch(row + #"(?=[ \t]*$)"#, in: string, before)?.range else { continue }
            var rows: [NSRange] = []
            done = separator.upperBound
            while let next = firstMatch(#"\G[ \t]*("# + row + ")", in: string,
                                        NSRange(location: done, length: line.upperBound - done)) {
                // This row is the header of another table.
                let rest = NSRange(location: next.range.upperBound, length: line.upperBound - next.range.upperBound)
                guard firstMatch(#"\G[ \t]*"# + inlineSeparator, in: string, rest) == nil else { break }
                rows.append(next.range(at: 1))
                done = next.range.upperBound
            }
            edits += read(header: header, separator: separator, rows: rows, string)
        }
        return edits
    }

    private static func read(header: NSRange, separator: NSRange, rows: [NSRange], _ string: NSString) -> [Edit] {
        let names = cells(string.substring(with: header))
        // The names are read with every row. Alone, they are all there is to read.
        let title = rows.isEmpty ? names.filter { !isBlank($0) }.joined(separator: ", ") : ""
        return [(Range(header)!, title + rowEnd), (Range(separator)!, "")] + rows.map { row in
            (Range(row)!, spoken(cells(string.substring(with: row)), names) + rowEnd)
        }
    }
    private static func spoken(_ row: [String], _ names: [String]) -> String {
        row.enumerated().compactMap { index, value in
            guard !isBlank(value) else { return nil }
            guard index < names.count, !isBlank(names[index]) else { return value }
            return names[index] + (names[index].hasSuffix(":") ? " " : ": ") + value
        }.joined(separator: ", ")
    }
    private static func isBlank(_ cell: String) -> Bool { cell.allSatisfy { "-–— ".contains($0) } }

    private static func cells(_ row: String) -> [String] {
        // An escaped pipe belongs to the cell.
        var text = row.replacingOccurrences(of: #"\|"#, with: "\u{E001}").trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{E001}", with: "|")
        }
    }
    private static func matches(_ pattern: String, in string: NSString, _ range: NSRange) -> [NSTextCheckingResult] {
        (try? NSRegularExpression(pattern: pattern))?.matches(in: string as String, range: range) ?? []
    }
    private static func firstMatch(_ pattern: String, in string: NSString, _ range: NSRange) -> NSTextCheckingResult? {
        (try? NSRegularExpression(pattern: pattern))?.firstMatch(in: string as String, range: range)
    }
}

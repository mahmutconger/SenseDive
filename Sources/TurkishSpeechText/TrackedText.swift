import Foundation

/// Text that remembers which part of its source each piece came from, also after replacements.
/// All offsets count UTF-16 units, as NSString does.
public struct TrackedText: Sendable, Equatable {
    public private(set) var text = ""
    private var starts: [Int] = []
    private var ends: [Int] = []

    public init(_ source: String) {
        var offset = 0
        for character in source {
            // Typed and stored forms of "ş" or "é" must match the same patterns.
            let part = String(character).precomposedStringWithCanonicalMapping
            let end = offset + character.utf16.count
            add(part, from: offset, to: end)
            offset = end
        }
    }
    /// The closure gets each match and its groups. Nil leaves the match as it is.
    public mutating func replace(_ pattern: String, with replacement: ([String]) -> String?) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let string = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: string.length))
        replace(matches.compactMap { match in
            let groups = (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : string.substring(with: range)
            }
            guard match.range.length > 0, let new = replacement(groups) else { return nil }
            return (match.range.location..<match.range.upperBound, new)
        })
    }
    /// The ranges must be in order, not empty, and must not overlap.
    public mutating func replace(_ edits: [(range: Range<Int>, text: String)]) {
        guard !edits.isEmpty else { return }
        let old = self
        (text, starts, ends) = ("", [], [])
        var done = 0
        for (range, new) in edits {
            keep(old, done..<range.lowerBound)
            add(new, from: old.starts[range.lowerBound], to: old.ends[range.upperBound - 1])
            done = range.upperBound
        }
        keep(old, done..<old.starts.count)
    }
    /// The part of the source that a part of this text came from. Spaces at its edges do not count.
    /// Nil if nothing else is in it.
    public func source(of range: Range<Int>) -> Range<Int>? {
        let units = Array(text.utf16)
        guard range.lowerBound >= 0, range.upperBound <= units.count else { return nil }
        let visible = range.filter { Unicode.Scalar(units[$0])?.properties.isWhitespace != true }
        guard let first = visible.first, let last = visible.last else { return nil }
        return starts[first]..<max(ends[last], starts[first])
    }
    /// The text that came from the source after this offset, also if it began before it.
    public func text(after offset: Int) -> String {
        position(after: offset).map { (text as NSString).substring(from: $0) } ?? ""
    }
    /// Where the text that came from the source after this offset begins. Nil if there is none.
    public func position(after offset: Int) -> Int? { ends.firstIndex { $0 > offset } }
    private mutating func add(_ part: String, from start: Int, to end: Int) {
        text += part
        starts += repeatElement(start, count: part.utf16.count)
        ends += repeatElement(end, count: part.utf16.count)
    }
    private mutating func keep(_ old: TrackedText, _ range: Range<Int>) {
        text += (old.text as NSString).substring(with: NSRange(range))
        starts += old.starts[range]
        ends += old.ends[range]
    }
}

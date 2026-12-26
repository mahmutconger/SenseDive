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
        let old = self
        let string = old.text as NSString
        let matches = regex.matches(in: old.text, range: NSRange(location: 0, length: string.length))
        guard !matches.isEmpty else { return }
        (text, starts, ends) = ("", [], [])
        var done = 0
        for match in matches where match.range.length > 0 {
            let groups = (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : string.substring(with: range)
            }
            guard let new = replacement(groups) else { continue }
            let range = match.range
            keep(old, done..<range.location)
            add(new, from: old.starts[range.location], to: old.ends[range.upperBound - 1])
            done = range.upperBound
        }
        keep(old, done..<string.length)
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

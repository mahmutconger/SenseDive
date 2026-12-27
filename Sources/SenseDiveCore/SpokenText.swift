import Foundation

/// A spoken question while it is recognized. Each part changes until it is final.
public struct SpokenText: Equatable, Sendable {
    private var done = "", current = ""
    public init() {}

    public mutating func add(_ part: String, isFinal: Bool) {
        if isFinal {
            done = Self.join(done, part)
            current = ""
        } else {
            current = part
        }
    }
    public var text: String { Self.join(done, current) }

    /// Puts one space between two parts, whether they bring their own or not.
    public static func join(_ first: String, _ second: String) -> String {
        [first, second].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

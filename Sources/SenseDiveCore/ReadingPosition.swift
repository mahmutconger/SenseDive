/// The sentence being read, and where a skip leads.
public struct ReadingPosition: Sendable {
    /// Going back after this long repeats the sentence. Before, it goes to the one before it.
    public static let repeatAfter = Duration.seconds(2)

    public let count: Int
    public private(set) var index = 0
    private var since: ContinuousClock.Instant

    public init(count: Int, at time: ContinuousClock.Instant = .now) {
        self.count = count
        since = time
    }
    public mutating func move(to index: Int, at time: ContinuousClock.Instant = .now) {
        guard (0..<count).contains(index) else { return }
        self.index = index
        since = time
    }
    public func back(at time: ContinuousClock.Instant = .now) -> Int {
        since.duration(to: time) > Self.repeatAfter ? index : max(index - 1, 0)
    }
    /// Nil after the last sentence.
    public var next: Int? { index + 1 < count ? index + 1 : nil }
}

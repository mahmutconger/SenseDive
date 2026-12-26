/// Holds automatic reading when answers come too often. An agent with an open
/// microphone can hear an answer from the speakers and reply to it, again and again.
/// Silence ends such a loop.
public struct EchoBrake: Sendable {
    public static let limit = 3
    public static let period: Duration = .seconds(60)
    private var reads: [ContinuousClock.Instant] = []

    public init() {}

    /// Counts the read if it may start.
    public mutating func allows(at time: ContinuousClock.Instant = .now) -> Bool {
        reads.removeAll { $0.duration(to: time) >= Self.period }
        guard reads.count < Self.limit else { return false }
        reads.append(time)
        return true
    }
    public mutating func reset() { reads = [] }
}

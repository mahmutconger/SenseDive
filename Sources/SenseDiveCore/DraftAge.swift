/// Tells a draft that was left behind from one that is still being typed.
public struct DraftAge: Sendable {
    public static let limit: Duration = .seconds(30)
    private var lastEdit: ContinuousClock.Instant?
    /// When the first character of the draft arrived.
    public private(set) var started: ContinuousClock.Instant?

    public init() {}

    public mutating func edited(at time: ContinuousClock.Instant = .now) {
        lastEdit = time
        if started == nil { started = time }
    }
    public mutating func cleared() {
        lastEdit = nil
        started = nil
    }
    public func isStale(at time: ContinuousClock.Instant = .now) -> Bool {
        guard let lastEdit else { return false }
        return lastEdit.duration(to: time) >= Self.limit
    }
}

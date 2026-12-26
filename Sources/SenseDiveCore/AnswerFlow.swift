/// Tells the next part of one answer from a new answer by the pause between them.
public struct AnswerFlow: Sendable {
    /// A new question and its answer take longer than this.
    public static let window: Duration = .seconds(4)
    private var lastSubmission: ContinuousClock.Instant?
    /// The newest submission was refused, so its remaining parts are refused too.
    public private(set) var refused = false

    public init() {}

    /// `start` is when the first character of the new text arrived. Typing a long
    /// part can take any time, so the moment of the Return would not work here.
    public func follows(startedAt start: ContinuousClock.Instant) -> Bool {
        guard let lastSubmission else { return false }
        return lastSubmission.duration(to: start) < Self.window
    }
    public mutating func submitted(refused: Bool = false, at time: ContinuousClock.Instant = .now) {
        lastSubmission = time
        self.refused = refused
    }
    public mutating func reset() { self = AnswerFlow() }
}

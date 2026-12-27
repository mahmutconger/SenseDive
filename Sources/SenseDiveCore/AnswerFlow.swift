/// Tells the next part of one answer from a new answer by the pause between them.
public struct AnswerFlow: Sendable {
    /// A new question and its answer take longer than this.
    public static let window: Duration = .seconds(4)
    private var lastSubmission: ContinuousClock.Instant?
    private var lastSource: ReplySource?
    /// The newest submission was refused, so its remaining parts are refused too.
    public private(set) var refused = false

    public init() {}

    /// `start` is when the first character of the new text arrived. Typing a long
    /// part can take any time, so the moment of the Return would not work here.
    /// Text from another source never continues an answer.
    public func follows(startedAt start: ContinuousClock.Instant, from source: ReplySource = .panel) -> Bool {
        guard !source.sendsWholeAnswers, let lastSubmission, lastSource == source else { return false }
        return lastSubmission.duration(to: start) < Self.window
    }
    /// `ends` says that the text carried the end mark. Nothing more belongs to a refused answer then.
    public mutating func submitted(refused: Bool = false, ends: Bool = false, at time: ContinuousClock.Instant = .now,
                                   from source: ReplySource = .panel) {
        guard !source.sendsWholeAnswers else {
            // A whole answer takes the place of the one before it, so nothing can continue that one.
            // The rest of a refused answer must still be recognized.
            if !refused, !self.refused { reset() }
            return
        }
        guard !(refused && ends) else { return reset() }
        lastSubmission = time
        lastSource = source
        self.refused = refused
    }
    public mutating func reset() { self = AnswerFlow() }
}

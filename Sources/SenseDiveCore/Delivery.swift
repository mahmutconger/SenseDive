/// How one submitted answer ended. No case carries answer text.
public enum DeliveryOutcome: Sendable, Hashable {
    case shown, spoken
    case stopped, replaced
    case speechNeverStarted, speechTimedOut, speechCancelled, noVoice
    /// Kept until the user asks for it, because another answer was being read.
    case held
    /// Kept and visible, but reading was muted.
    case muted
    /// Kept and visible, but not read automatically.
    case skipped(ReplyIssue)
    case rejected(ReplyIssue)
}

/// Counts submissions in memory. Every submission ends with exactly one outcome.
/// Answers that never reached the field cannot be counted here.
public struct DeliveryLog: Sendable {
    public private(set) var isOpen = false
    /// How the newest accepted answer ended.
    public private(set) var last: DeliveryOutcome?
    public private(set) var outcomes: [DeliveryOutcome: Int] = [:]

    public init() {}

    public var received: Int { outcomes.values.reduce(isOpen ? 1 : 0, +) }
    public var spoken: Int { outcomes[.spoken] ?? 0 }
    public var rejected: Int {
        outcomes.reduce(0) { sum, entry in
            if case .rejected = entry.key { return sum + entry.value }
            return sum
        }
    }

    public mutating func open() {
        close(.replaced)
        isOpen = true
    }

    /// Counts a refused submission. The answer being read, if any, goes on.
    public mutating func reject(_ issue: ReplyIssue) {
        outcomes[.rejected(issue), default: 0] += 1
    }

    /// Counts an answer that waits. The answer being read goes on.
    public mutating func hold() { outcomes[.held, default: 0] += 1 }

    /// Late or repeated endings are ignored.
    @discardableResult public mutating func close(_ outcome: DeliveryOutcome) -> Bool {
        guard isOpen else { return false }
        isOpen = false
        last = outcome
        outcomes[outcome, default: 0] += 1
        return true
    }

    /// Reopens the newest answer because another part of it arrived.
    public mutating func resume() {
        guard !isOpen, let last else { return }
        outcomes[last, default: 1] -= 1
        if outcomes[last] == 0 { outcomes[last] = nil }
        self.last = nil
        isOpen = true
    }
}

import Foundation

/// Keeps automatic reading off until a time. The end is checked against the clock,
/// so it is right even if the Mac slept meanwhile.
public struct Mute: Sendable, Equatable {
    /// In minutes.
    public static let choices = [30, 60, 120]
    public let until: Date

    public init(minutes: Int, from now: Date = .now) {
        until = now.addingTimeInterval(Double(minutes) * 60)
    }
    /// Continues a stored mute. Nil if it is over, or further away than any choice, as after a clock change.
    public init?(until: Date, now: Date = .now) {
        let rest = until.timeIntervalSince(now)
        guard rest > 0, rest <= Double(Self.choices.max() ?? 0) * 60 else { return nil }
        self.until = until
    }
    public func isActive(at date: Date = .now) -> Bool { date < until }
}

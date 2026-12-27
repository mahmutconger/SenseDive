import Foundation

/// What the questions of this month cost, in US dollars. An estimate from the token counts that the API reports.
public struct Spending: Codable, Equatable, Sendable {
    private var month = ""
    private var dollars = 0.0
    public init() {}

    public mutating func add(_ cost: Double, at date: Date = .now) {
        dollars = total(at: date) + cost
        month = Self.month(date)
    }
    public func total(at date: Date = .now) -> Double { month == Self.month(date) ? dollars : 0 }
    private static func month(_ date: Date) -> String { date.formatted(.iso8601.year().month()) }
}

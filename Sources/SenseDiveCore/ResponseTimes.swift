/// How long the latest answers took. Only times are kept, in memory.
public struct ResponseTimes: Sendable {
    public static let limit = 50
    private var times: [Duration] = []

    public init() {}

    public mutating func add(_ time: Duration) {
        times.append(max(time, .zero))
        if times.count > Self.limit { times.removeFirst() }
    }
    public var count: Int { times.count }
    public var last: Duration? { times.last }
    /// One slow answer does not change it much, unlike an average.
    public var median: Duration? {
        guard !times.isEmpty else { return nil }
        let sorted = times.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

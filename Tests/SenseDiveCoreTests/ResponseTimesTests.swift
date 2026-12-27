import Testing
import SenseDiveCore

@Test func medianIgnoresOneSlowAnswer() {
    var times = ResponseTimes()
    #expect(times.last == nil && times.median == nil)
    for seconds in [1, 30, 2] { times.add(.seconds(seconds)) }
    #expect(times.last == .seconds(2) && times.median == .seconds(2))
    times.add(.seconds(4))
    #expect(times.median == .seconds(3))
}
@Test func onlyTheLatestTimesAreKept() {
    var times = ResponseTimes()
    for _ in 0..<ResponseTimes.limit { times.add(.seconds(9)) }
    for _ in 0..<ResponseTimes.limit { times.add(.seconds(1)) }
    #expect(times.count == ResponseTimes.limit && times.median == .seconds(1))
    times.add(.seconds(-1))
    #expect(times.last == .zero)
}

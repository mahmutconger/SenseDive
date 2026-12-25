import Testing
import SenseDiveCore

@Test func fourthReadInAMinuteWaits() {
    var brake = EchoBrake()
    let start = ContinuousClock.now
    for second in [0, 15, 30] {
        let ok = brake.allows(at: start + .seconds(second))
        #expect(ok)
    }
    let fourth = brake.allows(at: start + .seconds(45))
    #expect(!fourth)
    let later = brake.allows(at: start + .seconds(60))
    #expect(later)
}
@Test func brakeResets() {
    var brake = EchoBrake()
    let start = ContinuousClock.now
    for _ in 0..<EchoBrake.limit { _ = brake.allows(at: start) }
    brake.reset()
    let ok = brake.allows(at: start)
    #expect(ok)
}

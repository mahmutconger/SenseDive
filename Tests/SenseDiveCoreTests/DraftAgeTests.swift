import Testing
import SenseDiveCore

@Test func draftBecomesStaleOnlyWhenLeftAlone() {
    let start = ContinuousClock.now
    var age = DraftAge()
    #expect(!age.isStale(at: start))
    age.edited(at: start)
    #expect(!age.isStale(at: start + .seconds(29)))
    #expect(age.isStale(at: start + .seconds(30)))
    age.edited(at: start + .seconds(29))
    #expect(!age.isStale(at: start + .seconds(30)))
    age.cleared()
    #expect(!age.isStale(at: start + .seconds(90)))
}

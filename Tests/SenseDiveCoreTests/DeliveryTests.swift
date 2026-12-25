import Testing
import SenseDiveCore

@Test func deliveryEndsOnce() {
    var log = DeliveryLog()
    log.open()
    #expect(log.received == 1)
    let first = log.close(.spoken)
    let late = log.close(.speechTimedOut)
    #expect(first && !late)
    #expect(log.outcomes == [.spoken: 1])
}
@Test func newDeliveryReplacesOpenOne() {
    var log = DeliveryLog()
    log.open()
    log.open()
    log.close(.skipped(.long))
    #expect(log.outcomes == [.replaced: 1, .skipped(.long): 1])
    #expect(log.received == 2 && log.rejected == 0 && log.spoken == 0)
}
@Test func rejectionLeavesOpenDeliveryAlone() {
    var log = DeliveryLog()
    log.open()
    log.reject(.sensitive)
    #expect(log.isOpen && log.received == 2 && log.rejected == 1)
    let finished = log.close(.spoken)
    #expect(finished && log.spoken == 1)
}
@Test func closingWithoutDeliveryCountsNothing() {
    var log = DeliveryLog()
    let closed = log.close(.spoken)
    #expect(!closed && log.received == 0)
}

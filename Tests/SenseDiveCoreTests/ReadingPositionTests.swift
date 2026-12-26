import Testing
import SenseDiveCore

@Test func goingBackRepeatsFirstThenMovesBack() {
    let start = ContinuousClock.now
    var position = ReadingPosition(count: 3, at: start)
    position.move(to: 2, at: start)
    #expect(position.back(at: start + .seconds(5)) == 2)
    #expect(position.back(at: start + .seconds(1)) == 1)
    // Two quick presses go back two sentences.
    position.move(to: 1, at: start + .seconds(1))
    #expect(position.back(at: start + .milliseconds(1300)) == 0)
}
@Test func skippingStaysInsideTheAnswer() {
    let start = ContinuousClock.now
    var position = ReadingPosition(count: 2, at: start)
    #expect(position.back(at: start) == 0)
    #expect(position.next == 1)
    position.move(to: 1, at: start)
    #expect(position.next == nil)
    position.move(to: 7, at: start)
    #expect(position.index == 1)
    #expect(ReadingPosition(count: 1).next == nil)
}

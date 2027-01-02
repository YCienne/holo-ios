import HoloCore
import Testing

@Suite("Counting messages per second")
struct MessageRateTests {
    private func rate(of count: Int, over period: Duration) -> Int {
        var rate = MessageRate()
        for _ in 0..<count { rate.add() }
        rate.finishPeriod(lasting: period)
        return rate.perSecond
    }

    @Test("Divides by the real length of the period", arguments: [
        (30, Duration.seconds(1), 30),
        (33, .milliseconds(1100), 30),
        (15, .milliseconds(500), 30),
        (0, .seconds(1), 0),
    ])
    func dividesByPeriod(count: Int, period: Duration, expected: Int) {
        #expect(rate(of: count, over: period) == expected)
    }

    @Test("Starts each period from zero, so it drops when messages stop")
    func startsAgain() {
        var rate = MessageRate()
        rate.add()
        rate.finishPeriod(lasting: .seconds(1))
        #expect(rate.perSecond == 1)
        rate.finishPeriod(lasting: .seconds(1))
        #expect(rate.perSecond == 0)
    }

    @Test("Keeps counting when a period has no length")
    func emptyPeriod() {
        var rate = MessageRate()
        rate.add()
        rate.finishPeriod(lasting: .zero)
        #expect(rate.perSecond == 0)
        rate.finishPeriod(lasting: .seconds(1))
        #expect(rate.perSecond == 1)
    }
}

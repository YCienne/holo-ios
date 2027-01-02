/// Counts messages, and turns the count into how many arrive each second.
public struct MessageRate: Sendable {
    /// The rate over the last finished period.
    public private(set) var perSecond = 0
    private var count = 0

    public init() {}

    public mutating func add() {
        count += 1
    }

    /// Ends the current period. Takes its real length, because a timer set to
    /// one second always fires a little late.
    public mutating func finishPeriod(lasting period: Duration) {
        guard period > .zero else { return }
        perSecond = Int((Double(count) / (period / .seconds(1))).rounded())
        count = 0
    }
}

/// Plays received frames slightly behind live, so that there is normally a next
/// frame to blend towards.
///
/// Without this the figure chases the newest frame, then slows down until
/// another arrives: a visible pulse at 15 updates a second. The numbers are the
/// web app's, so both apps move alike. All times are in milliseconds.
public struct FramePlayback: Sendable {
    /// The most delay playback may add. Past this, waiting costs more than the
    /// slightly uneven movement it would hide.
    public static let longestWait = 100.0

    /// Used until there are two frames to measure: the gap at 15 a second.
    private static let firstWait = 67.0
    /// How much recent history the timing is worked out from.
    private static let history = 2000.0
    /// The wait covers this share of recent frames. Covering all of them would
    /// let a single lost or late frame delay everything after it.
    private static let coveredShare = 0.8
    /// Changes in delay are spread out by playing up to 10% faster or slower,
    /// which isn't noticeable. Jumping would be.
    private static let largestSpeedChange = 0.1
    /// A difference too big to spread out means the timing has really changed,
    /// so start again from it.
    private static let jumpThreshold = 250.0
    /// While nothing is drawn, nothing uses up the frames that keep arriving.
    private static let mostFrames = 60
    /// Four times what a normal call needs for its history. Without a limit, a
    /// sender that floods us could slow down every drawn frame.
    private static let mostArrivals = 240

    private struct Arrival {
        let time: Double
        /// Arrival time minus the sender's time. The two clocks differ, so this
        /// means nothing alone, but comparing two shows which took longer.
        let transit: Double
        /// Time since the frame before it, by the sender's clock.
        let gap: Double?
    }

    private var frames: [PoseFrame] = []
    private var arrivals: [Arrival] = []
    /// Playback shows the sender's time `now - delay`.
    private var delay: Double?
    private var lastRead = 0.0

    public init() {}

    public mutating func add(_ frame: PoseFrame, at now: Double) {
        if let previous = frames.last, frame.time <= previous.time {
            // Newer by `seq` but not by time: the sender's clock went
            // backwards, so nothing known about the timing holds any more.
            frames = []
            arrivals = []
            delay = nil
        }
        let gap = arrivals.isEmpty ? nil : frames.last.map { frame.time - $0.time }
        arrivals.removeAll { now - $0.time >= Self.history }
        arrivals = arrivals.suffix(Self.mostArrivals - 1) + [Arrival(time: now, transit: now - frame.time, gap: gap)]
        frames = frames.suffix(Self.mostFrames - 1) + [frame]
    }

    /// The pose to draw now, or nil before the first frame.
    public mutating func frame(at now: Double) -> PoseFrame? {
        guard let newest = frames.last, let target = targetDelay() else { return nil }

        let delay: Double
        if let current = self.delay, abs(target - current) <= Self.jumpThreshold {
            let largestChange = max(0, (now - lastRead) * Self.largestSpeedChange)
            delay = current + min(max(target - current, -largestChange), largestChange)
        } else {
            delay = target
        }
        self.delay = delay
        lastRead = now

        let playbackTime = now - delay
        guard let next = frames.firstIndex(where: { $0.time > playbackTime }) else {
            // The next frame is late. Hold the last pose rather than guess.
            frames = [newest]
            return newest
        }
        guard next > 0 else { return frames[0] }

        // Everything before the pair being blended is finished with.
        frames.removeFirst(next - 1)
        let (older, newer) = (frames[0], frames[1])
        return older.blended(towards: newer, by: (playbackTime - older.time) / (newer.time - older.time))
    }

    /// How far playback is running behind the quickest recent frame.
    public var wait: Double? {
        guard let delay, let quickestTransit else { return nil }
        return delay - quickestTransit
    }

    /// The quickest recent frame is the reference for "on time".
    private var quickestTransit: Double? {
        arrivals.lazy.map(\.transit).min()
    }

    private func targetDelay() -> Double? {
        guard let quickestTransit else { return nil }
        // To blend all the way from one frame to the next, the next must be
        // here before playback reaches the first. That takes the gap between
        // them, plus however late the next one was.
        let waits = arrivals.compactMap { arrival in
            arrival.gap.map { $0 + arrival.transit - quickestTransit }
        }.sorted()
        let covered = Int((Double(waits.count) * Self.coveredShare).rounded(.up)) - 1
        let wait = waits.indices.contains(covered) ? waits[covered] : Self.firstWait
        return quickestTransit + min(wait, Self.longestWait)
    }
}

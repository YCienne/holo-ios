import HoloCore
import Testing

/// Carried over from the web app's createFramePlayback.test.ts.
@Suite("Playing frames slightly behind live")
struct FramePlaybackTests {
    /// The sender's clock is far from ours, as it is on a real call.
    private static let clockDifference = 5_000_000.0
    private static let drawInterval = 1000.0 / 60

    private struct Shown {
        let now: Double
        let frame: PoseFrame
        var x: Double { Double(frame.joints[.nose]?.position.x ?? .nan) }
    }

    /// Someone moving at a steady metre a second, so `x` in metres is also the
    /// time in seconds: easy to check both speed and delay.
    private func frame(_ seq: Int, capturedAt: Double) -> PoseFrame {
        PoseFrame(
            seq: seq,
            time: capturedAt + Self.clockDifference,
            head: Rotation.none,
            face: [:],
            joints: [.nose: Joint(position: SIMD3(Float(capturedAt / 1000), 0, 0), visibility: 1)]
        )
    }

    /// Delivers frames after `transit` (nil: lost) and draws 60 times a second.
    private func play(_ captureTimes: [Double], until end: Double, transit: (Int) -> Double?) -> [Shown] {
        var playback = FramePlayback()
        var pending = captureTimes.enumerated().compactMap { seq, capturedAt in
            transit(seq).map { (arrivesAt: capturedAt + $0, frame: frame(seq, capturedAt: capturedAt)) }
        }[...]
        var shown: [Shown] = []
        for now in stride(from: 0, to: end, by: Self.drawInterval) {
            while let next = pending.first, next.arrivesAt <= now {
                playback.add(next.frame, at: next.arrivesAt)
                pending.removeFirst()
            }
            if let frame = playback.frame(at: now) { shown.append(Shown(now: now, frame: frame)) }
        }
        return shown
    }

    private func every(_ interval: Double, until end: Double) -> [Double] {
        (0..<Int(end / interval)).map { Double($0) * interval }
    }

    /// Leaves out the first seconds, while the timing is still being learned.
    private func settled(_ shown: [Shown]) -> [Shown] {
        shown.filter { $0.now > 3000 }
    }

    private func speeds(_ shown: [Shown]) -> [Double] {
        zip(shown, shown.dropFirst()).map { ($1.x - $0.x) / (($1.now - $0.now) / 1000) }
    }

    private func averageDelay(_ shown: [Shown]) -> Double {
        shown.map { $0.now - $0.x * 1000 }.reduce(0, +) / Double(shown.count)
    }

    @Test("Has nothing to show before the first frame, then shows it at once")
    func firstFrame() {
        var playback = FramePlayback()
        #expect(playback.frame(at: 0) == nil)
        playback.add(frame(0, capturedAt: 0), at: 50)
        #expect(playback.frame(at: 51) == frame(0, capturedAt: 0))
    }

    @Test("Moves at an even speed, about one update behind", arguments: [15.0, 30.0])
    func evenSpeed(rate: Double) {
        let shown = settled(play(every(1000 / rate, until: 6000), until: 6000) { _ in 50 })
        #expect(!shown.isEmpty)
        #expect(speeds(shown).allSatisfy { abs($0 - 1) < 0.05 })
        #expect(abs(averageDelay(shown) - (50 + 1000 / rate)) < 5)
    }

    @Test("Stays even when frames arrive at uneven times")
    func unevenArrivals() {
        let shown = settled(play(every(1000 / 30, until: 6000), until: 6000) { 50 + Double($0 % 3) * 10 })
        #expect(!shown.isEmpty)
        #expect(speeds(shown).allSatisfy { $0 > 0.85 && $0 < 1.15 })
    }

    @Test("Adds no more delay for the occasional lost frame")
    func lostFrames() {
        let shown = settled(play(every(1000 / 30, until: 6000), until: 6000) { $0 % 10 == 0 ? nil : 50 })
        #expect(averageDelay(shown) < 50 + 1000 / 30 + 10)
    }

    @Test("Never waits longer than the limit, however slow the updates")
    func longestWait() {
        let ages = settled(play(every(400, until: 8000), until: 8000) { _ in 50 }).map { $0.now - $0.x * 1000 }
        // Right after a frame arrives, playback is at most the limit behind it.
        #expect((ages.min() ?? .infinity) <= 50 + FramePlayback.longestWait + Self.drawInterval)
    }

    @Test("Reports the delay it adds, without the network's share")
    func reportsWait() {
        var playback = FramePlayback()
        #expect(playback.wait == nil)
        var shownAge = 0.0
        for (seq, capturedAt) in every(1000 / 30, until: 3000).enumerated() {
            playback.add(frame(seq, capturedAt: capturedAt), at: capturedAt + 50)
            let x = Double(playback.frame(at: capturedAt + 50)?.joints[.nose]?.position.x ?? .nan)
            shownAge = capturedAt + 50 - x * 1000
        }
        #expect(abs((playback.wait ?? .nan) - (shownAge - 50)) < 0.05)
        #expect(abs((playback.wait ?? .nan) - 1000 / 30) < 0.05)
    }

    @Test("Only remembers the newest frames when it is flooded")
    func flood() {
        var playback = FramePlayback()
        // The first 100 took 10 ms, and the 300 after them 50 ms.
        for seq in 0..<400 {
            let time = Double(seq)
            playback.add(frame(seq, capturedAt: time), at: time + (seq < 100 ? 10 : 50))
        }
        _ = playback.frame(at: 450)
        // Against the quickest frame it remembers, a 50 ms one isn't late. Had
        // it kept the first ones, the wait would be about 40 ms longer.
        #expect((playback.wait ?? .infinity) < 2)
    }

    @Test("Never moves backwards when updates slow from 30 to 15 a second")
    func slowingDown() {
        let times = every(1000 / 30, until: 3000) + every(1000 / 15, until: 3000).map { $0 + 3000 }
        let shown = play(times, until: 6000) { _ in 50 }
        #expect(!shown.isEmpty)
        #expect(speeds(shown).allSatisfy { $0 >= 0 })
    }

    @Test("Holds the last pose when updates stop, without a new seq, so the idle movement can start")
    func updatesStop() {
        let shown = play(every(40, until: 1000), until: 3000) { _ in 50 }.filter { $0.now > 1200 }
        #expect(!shown.isEmpty)
        #expect(shown.allSatisfy { $0.frame == frame(24, capturedAt: 960) })
    }

    @Test("Picks up again promptly after a long pause")
    func longPause() {
        let times = every(1000 / 30, until: 1000) + every(1000 / 30, until: 2000).map { $0 + 11_000 }
        let shown = play(times, until: 13_000) { _ in 50 }.filter { $0.now > 11_200 }
        #expect(!shown.isEmpty)
        #expect(shown.allSatisfy { $0.now - $0.x * 1000 < 50 + FramePlayback.longestWait + Self.drawInterval })
    }

    @Test("Starts again if the sender's clock goes backwards")
    func clockGoesBack() {
        var playback = FramePlayback()
        playback.add(frame(1, capturedAt: 9000), at: 9050)
        _ = playback.frame(at: 9060)
        playback.add(frame(2, capturedAt: 100), at: 9100)
        #expect(playback.frame(at: 9110) == frame(2, capturedAt: 100))
    }

    @Test("Catches up when drawing starts again after a while")
    func drawingResumes() {
        var playback = FramePlayback()
        for (seq, capturedAt) in every(1000 / 30, until: 60_000).enumerated() {
            playback.add(frame(seq, capturedAt: capturedAt), at: capturedAt + 50)
        }
        let x = Double(playback.frame(at: 60_020)?.joints[.nose]?.position.x ?? 0)
        #expect(60_020 - x * 1000 < 50 + FramePlayback.longestWait)
    }
}

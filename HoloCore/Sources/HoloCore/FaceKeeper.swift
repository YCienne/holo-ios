import Foundation

/// Gives us a believable face when we are too far away to track it well.
///
/// It keeps the best face from when we were close, and moves that with our voice
/// and with blinks of its own. It only ever lives in memory.
public struct FaceKeeper: Sendable {
    /// Seconds between blinks. People don't blink like a clock.
    private static let blinkGaps: [Double] = [3.1, 4.4, 2.6, 3.8, 5.0]
    private static let blinkLength = 0.2
    private static let widestJaw: Float = 0.6
    /// How far the jaw opens for how loud the voice is. Normal speech is about
    /// 0.1 on the scale that goes to 1.
    private static let jawPerLoudness: Float = 3
    /// Quieter than this is background noise.
    private static let quietest: Float = 0.01

    private var kept: [String: Float]?
    private var lastHead = Rotation.none
    private var jaw: Float = 0
    private var lastUpdate: Double?
    private var nextBlink: Double?
    private var blinks = 0

    public init() {}

    /// The face to send now.
    /// - Parameters:
    ///   - seen: what the camera sees of our face, if anything.
    ///   - headTurn: the head's rotation from tracking the body.
    ///   - isBodySeen: whether we are in the picture at all.
    ///   - loudness: our voice, from 0 to 1, and 0 while muted.
    ///   - now: milliseconds.
    public mutating func face(
        _ seen: FaceReading, headTurn: SIMD4<Float>?, isFar: Bool, isBodySeen: Bool, loudness: Float, at now: Double
    ) -> FaceReading {
        let seconds = Float(min(max(now - (lastUpdate ?? now), 0), 250) / 1000)
        lastUpdate = now

        guard isFar else {
            keep(seen)
            return seen
        }
        let isSeen = !seen.scores.isEmpty
        // Nobody there, or never seen close up: don't make one up.
        guard var scores = kept, isSeen || isBodySeen else { return seen }

        if isSeen {
            lastHead = seen.head
        } else if let headTurn {
            lastHead = Rotation.blend(lastHead, headTurn, Smoothing.share(rate: 10, seconds: seconds))
        }
        let open = loudness > Self.quietest ? min(loudness * Self.jawPerLoudness, Self.widestJaw) : 0
        jaw = blend(jaw, open, Smoothing.share(rate: 20, seconds: seconds))
        scores["jawOpen"] = jaw
        let closed = blink(at: now / 1000)
        scores["eyeBlinkLeft"] = max(scores["eyeBlinkLeft"] ?? 0, closed)
        scores["eyeBlinkRight"] = max(scores["eyeBlinkRight"] ?? 0, closed)
        return FaceReading(head: lastHead, scores: scores)
    }

    /// Keeps a face that looks at the camera with open eyes and a closed mouth,
    /// because it may have to last for a while.
    private mutating func keep(_ seen: FaceReading) {
        let isCalm = ["eyeBlinkLeft", "eyeBlinkRight", "jawOpen"].allSatisfy { (seen.scores[$0] ?? 1) < 0.2 }
        // For a turn of 20 degrees, w is cos(10 degrees).
        if isCalm, abs(Rotation.normalized(seen.head).w) > 0.985 { kept = seen.scores }
    }

    private mutating func blink(at now: Double) -> Float {
        guard let start = nextBlink, now - start < 10 else {
            nextBlink = now + Self.blinkGaps[0]
            return 0
        }
        guard now >= start else { return 0 }
        guard now < start + Self.blinkLength else {
            blinks += 1
            nextBlink = now + Self.blinkGaps[blinks % Self.blinkGaps.count]
            return 0
        }
        return Float(sin((now - start) / Self.blinkLength * .pi))
    }
}

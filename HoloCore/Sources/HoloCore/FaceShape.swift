/// The simple face on the figure, worked out from the face scores. Every value
/// goes from 0 to 1, except where noted.
///
/// Left and right are the other person's own.
public struct FaceShape: Equatable, Sendable {
    public var leftEyeOpen: Float = 1
    public var rightEyeOpen: Float = 1
    /// Where the eyes look, from -1 to 1. Positive x is towards their left, and
    /// positive y is up.
    public var gaze = SIMD2<Float>(0, 0)
    public var mouthOpen: Float = 0
    /// From -1, a frown, to 1, a smile.
    public var smile: Float = 0
    /// Lips pushed together, as in "oo".
    public var pucker: Float = 0

    public static let neutral = FaceShape()

    public init() {}

    /// Missing scores count as 0, so an empty face is a neutral one.
    public init(scores: [String: Float]) {
        func score(_ name: String) -> Float { min(max(scores[name] ?? 0, 0), 1) }
        func average(_ name: String) -> Float { (score(name + "Left") + score(name + "Right")) / 2 }

        // Trackers rarely score a closed eye higher than about 0.8.
        leftEyeOpen = 1 - min(1, score("eyeBlinkLeft") / 0.8)
        rightEyeOpen = 1 - min(1, score("eyeBlinkRight") / 0.8)
        gaze = SIMD2(
            (score("eyeLookOutLeft") + score("eyeLookInRight") - score("eyeLookInLeft") - score("eyeLookOutRight")) / 2,
            average("eyeLookUp") - average("eyeLookDown")
        )
        mouthOpen = score("jawOpen")
        smile = average("mouthSmile") - average("mouthFrown")
        pucker = max(score("mouthPucker"), score("mouthFunnel"))
    }

    func moved(towards other: FaceShape, by share: Float) -> FaceShape {
        var face = self
        face.leftEyeOpen = blend(leftEyeOpen, other.leftEyeOpen, share)
        face.rightEyeOpen = blend(rightEyeOpen, other.rightEyeOpen, share)
        face.gaze = blend(gaze, other.gaze, share)
        face.mouthOpen = blend(mouthOpen, other.mouthOpen, share)
        face.smile = blend(smile, other.smile, share)
        face.pucker = blend(pucker, other.pucker, share)
        return face
    }
}

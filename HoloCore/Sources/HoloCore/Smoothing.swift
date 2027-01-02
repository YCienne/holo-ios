import Foundation

public enum Smoothing {
    /// The web app's rate for the body, the head and the face. It only has to
    /// take out tracking jitter, so it's quick, to add little delay.
    public static let movementRate: Float = 40

    /// How much of the way to a target to go after `seconds`, when the gap
    /// closes `rate` times a second.
    ///
    /// Unlike a fixed share per drawn frame, this looks the same at 60 and at
    /// 120 frames a second, and when drawing slows down.
    public static func share(rate: Float, seconds: Float) -> Float {
        guard seconds > 0 else { return 0 }
        return 1 - exp(-rate * seconds)
    }
}

/// The gentle movement that plays instead of a frozen figure.
public enum IdleMovement {
    /// How long without a new frame before it starts, in milliseconds.
    public static let timeout = 1000.0
    private static let breathSeconds: Float = 4
    private static let breathRadians: Float = 0.02

    /// A slow lean forward and back from the hips, like a calm breath.
    public static func lean(after seconds: Float) -> SIMD4<Float> {
        Rotation.around(SIMD3(1, 0, 0), by: sin(seconds / breathSeconds * 2 * .pi) * breathRadians)
    }
}

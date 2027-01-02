import Foundation
import HoloCore
import Testing

/// Carried over from the web app's smoothingRate.test.ts and idleLoop.test.ts.
@Suite("Smoothing and idle movement")
struct SmoothingTests {
    @Test("Follows the exponential decay formula")
    func formula() {
        #expect(abs(Smoothing.share(rate: 20, seconds: 1 / 60) - (1 - exp(-20 / 60))) < 1e-6)
    }

    @Test("Two half steps go as far as one whole step")
    func frameRateIndependent() {
        let half = Smoothing.share(rate: 20, seconds: 1 / 60)
        #expect(abs(half + (1 - half) * half - Smoothing.share(rate: 20, seconds: 1 / 30)) < 1e-5)
    }

    @Test("Goes nowhere in no time, and nearly all the way in a long time")
    func limits() {
        #expect(Smoothing.share(rate: 20, seconds: 0) == 0)
        let long = Smoothing.share(rate: 20, seconds: 0.5)
        #expect(long > 0.999 && long < 1)
    }

    @Test("Breathes from rest, to 0.02 radians after a second, and back after four", arguments: [
        (Float(0), Float(0)), (1, 0.02), (4, 0),
    ])
    func breathes(seconds: Float, radians: Float) {
        let lean = IdleMovement.lean(after: seconds)
        #expect(abs(2 * asin(lean.x) - radians) < 1e-5)
    }
}

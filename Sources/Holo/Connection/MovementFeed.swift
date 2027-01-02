import Foundation
import HoloCore
import os

/// The other person's movement on one connection: messages go in on WebRTC's
/// thread, and the pose to draw comes out on the main one.
///
/// Playback keeps a limited number of frames, so messages can't pile up when
/// nothing draws them.
final class MovementFeed: Sendable {
    private struct Contents {
        var receiver = FrameReceiver()
        var playback = FramePlayback()
        var rate = MessageRate()
    }

    private let contents = OSAllocatedUnfairLock(initialState: Contents())

    /// Milliseconds on this phone's own clock.
    static var now: Double { ProcessInfo.processInfo.systemUptime * 1000 }

    func receive(_ text: String) {
        let now = Self.now
        let isValid = contents.withLock { contents in
            do {
                guard let frame = try contents.receiver.receive(text) else { return true }
                contents.rate.add()
                contents.playback.add(frame, at: now)
                return true
            } catch {
                return false
            }
        }
        // Not the message itself, because movement is never stored.
        if !isValid { Logger.channels.error("Dropped a movement message that isn't a valid pose") }
    }

    /// The pose to draw at `now`, or nil before the first frame.
    func frame(at now: Double) -> PoseFrame? {
        contents.withLock { $0.playback.frame(at: now) }
    }

    /// How long playback waits to keep movement even, in milliseconds.
    var playbackWait: Double? {
        contents.withLock { $0.playback.wait }
    }

    /// Frames used per second since this was last called.
    func rate(over period: Duration) -> Int {
        contents.withLock {
            $0.rate.finishPeriod(lasting: period)
            return $0.rate.perSecond
        }
    }
}

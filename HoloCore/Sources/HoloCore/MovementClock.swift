/// Keeps the last frame of movement, and notices when no new one arrives.
struct MovementClock: Sendable {
    /// Held when nothing new arrives, also while a new connection replaces a
    /// lost one. Nil before the first.
    private(set) var lastFrame: PoseFrame?
    /// Whether to idle, because no new movement has arrived.
    private(set) var isIdle = false

    private var lastNewFrame: Double?
    private var lastUpdate: Double?
    private var idleSeconds: Float = 0

    /// Call once for each drawn frame, with the time in milliseconds. Gives the
    /// seconds since the last one.
    mutating func advance(to now: Double, with frame: PoseFrame?) -> Float {
        // Capped, so that the slow movements don't jump after a pause.
        let seconds = Float(min(max(now - (lastUpdate ?? now), 0), 250) / 1000)
        lastUpdate = now

        if let frame {
            if frame.seq != lastFrame?.seq { lastNewFrame = now }
            lastFrame = frame
        }
        isIdle = lastNewFrame.map { now - $0 >= IdleMovement.timeout } ?? true
        idleSeconds = isIdle ? idleSeconds + seconds : 0
        return seconds
    }

    /// The idle breath, or no rotation while there is movement.
    var lean: SIMD4<Float> {
        isIdle ? IdleMovement.lean(after: idleSeconds) : Rotation.none
    }
}

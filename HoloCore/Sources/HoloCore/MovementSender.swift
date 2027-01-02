import Foundation

/// Decides which frames to send, so that they average a number per second.
///
/// Each frame is checked against a steady schedule instead of the time since the
/// last one sent. Camera frames arrive slightly unevenly, so a plain "at least
/// 33 ms since the last" would skip one that came at 32 ms, and send too few.
public struct FrameLimiter: Sendable {
    private let interval: Double
    private let tolerance: Double
    private var nextDue: Double?

    /// `tolerance` is how early a frame may come, in milliseconds. It matters
    /// when the camera is no faster than the limit: without it, a frame that
    /// comes a moment early is lost, and no other can take its place.
    public init(perSecond: Double, tolerance: Double = 0) {
        interval = 1000 / perSecond
        self.tolerance = tolerance
    }

    /// `time` is when the frame was captured, in milliseconds.
    public mutating func allows(_ time: Double) -> Bool {
        guard let due = nextDue else {
            nextDue = time + interval
            return true
        }
        guard time >= due - tolerance else { return false }
        // After a gap, start a new schedule rather than rushing to catch up.
        nextDue = time - due > interval ? time + interval : due + interval
        return true
    }
}

/// The only way this app makes `pose` messages, so that nothing can be sent
/// while the hologram is off.
public struct MovementSender: Sendable {
    public static let framesPerSecond = 30.0

    public var hologram = HologramState.on
    /// Our step on the weak network ladder. Movement gives way before the voice.
    public var quality = QualityLevel.normal {
        didSet {
            guard quality != oldValue else { return }
            limiter = Self.limiter(perSecond: quality == .reduced ? Self.framesPerSecond / 2 : Self.framesPerSecond)
        }
    }
    private var limiter = limiter(perSecond: framesPerSecond)
    /// Keeps counting while the hologram is off, as the protocol asks.
    private var seq = 0

    public init() {}

    private static func limiter(perSecond: Double) -> FrameLimiter {
        FrameLimiter(perSecond: perSecond, tolerance: 250 / framesPerSecond)
    }

    /// The message to send now, or nil when nothing may be sent: the hologram is
    /// off, the network is too weak, or the last frame was too recent. The face is only read when it will
    /// be sent, because reading it costs time and heat.
    public mutating func message(
        at time: Double, joints: [JointName: Joint] = [:], reading readFace: () -> FaceReading
    ) throws -> String? {
        guard hologram == .on, quality != .frozen, limiter.allows(time) else { return nil }
        let face = readFace()
        let joints = quality == .reduced ? BodyReading.withoutLegs(joints) : joints
        let frame = PoseFrame(seq: seq, time: time, head: face.head, face: face.scores, joints: joints)
        seq += 1
        return try frame.encoded()
    }
}

extension PoseFrame {
    /// A `pose` message as JSON, rounded as docs/protocol.md says. The trackers
    /// give far more digits than they can measure, and those would be most of
    /// the message.
    public func encoded() throws -> String {
        try Message(self).messageText()
    }

    private struct Message: Encodable {
        struct Joint: Encodable {
            let x, y, z, visibility: Double
        }

        let type = "pose"
        let seq: Int
        let t: Double
        let head: [Double]
        let face: [String: Double]
        let joints: [String: Joint]

        init(_ frame: PoseFrame) {
            seq = frame.seq
            t = Self.round(frame.time, 10)
            head = [frame.head.x, frame.head.y, frame.head.z, frame.head.w].map { Self.round(Double($0), 10_000) }
            face = frame.face.mapValues { Self.round(Double($0), 100) }
            joints = frame.joints.reduce(into: [:]) { joints, joint in
                let position = joint.value.position
                joints[joint.key.rawValue] = Joint(
                    x: Self.round(Double(position.x), 1000),
                    y: Self.round(Double(position.y), 1000),
                    z: Self.round(Double(position.z), 1000),
                    visibility: Self.round(Double(joint.value.visibility), 100)
                )
            }
        }

        /// JSON has no way to write infinity, so one bad number would cost the
        /// whole frame. Adding 0 turns -0 into 0, which is shorter.
        private static func round(_ value: Double, _ factor: Double) -> Double {
            guard value.isFinite else { return 0 }
            return (value * factor).rounded() / factor + 0
        }
    }
}

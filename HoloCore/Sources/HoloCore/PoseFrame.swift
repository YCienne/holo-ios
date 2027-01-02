/// Where one joint is, in metres from the hips. Y points up, and Z towards the
/// sender's camera.
public struct Joint: Equatable, Sendable {
    public var position: SIMD3<Float>
    /// How sure the sender is, from 0 to 1. Below 0.5, hide the joint instead
    /// of guessing where it is.
    public var visibility: Float

    public init(position: SIMD3<Float>, visibility: Float) {
        self.position = position
        self.visibility = visibility
    }
}

/// One moment of the other person's movement.
public struct PoseFrame: Equatable, Sendable {
    /// Goes up by 1 with each frame.
    public var seq: Int
    /// When it was captured, in milliseconds on the sender's own clock. Only
    /// the difference between two frames means anything here.
    public var time: Double
    /// The head's rotation as a quaternion: x, y, z, w.
    public var head: SIMD4<Float>
    /// Blendshape names with scores from 0 to 1. Empty when the sender's face
    /// wasn't found, and then `head` isn't a measurement either.
    public var face: [String: Float]
    /// Joints the sender couldn't see can be missing.
    public var joints: [JointName: Joint]

    public init(seq: Int, time: Double, head: SIMD4<Float>, face: [String: Float], joints: [JointName: Joint]) {
        self.seq = seq
        self.time = time
        self.head = head
        self.face = face
        self.joints = joints
    }
}

extension PoseFrame {
    private struct Fields: Decodable {
        struct Joint: Decodable {
            let x, y, z, visibility: Float
        }

        let seq: Int
        let t: Double
        let head: [Float]
        let face: [String: Float]
        let joints: [String: Joint]
    }

    /// In bytes. A full frame is about 2 KB, or 4 KB without rounding, so a
    /// real one never comes close.
    public static let largestMessage = 16 * 1024

    /// Checks a raw `movement` message. Throws the reason if it has to be
    /// dropped: one bad value drops the whole frame, because the next one is
    /// only a few hundredths of a second away.
    public init(parsing text: String) throws(MessageError) {
        // Before reading any of it, so that a huge message costs us nothing.
        guard text.utf8.count <= Self.largestMessage else { throw .tooLarge }
        let incoming = try IncomingMessage(text)
        guard incoming.type == "pose" else { throw .unknownType(incoming.type) }
        let fields = try incoming.fields(Fields.self)

        // Checked here because SIMD4 would stop the app on any other length.
        guard fields.head.count == 4 else { throw .malformed(type: incoming.type) }

        var joints: [JointName: Joint] = [:]
        for (name, joint) in fields.joints {
            guard let name = JointName(rawValue: name) else { throw .malformed(type: incoming.type) }
            joints[name] = Joint(position: SIMD3(joint.x, joint.y, joint.z), visibility: joint.visibility)
        }

        self.init(seq: fields.seq, time: fields.t, head: SIMD4(fields.head), face: fields.face, joints: joints)
    }
}

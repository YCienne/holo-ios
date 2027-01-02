/// Everything needed to draw the figure once. Positions are in metres, with the
/// floor at y = 0 and the figure facing z.
public struct FigurePose: Equatable, Sendable {
    public struct Dot: Equatable, Sendable {
        public var position = SIMD3<Float>(0, 0, 0)
        /// From 0, hidden, to 1.
        public var opacity: Float = 0
    }

    public struct Limb: Equatable, Sendable {
        public var start = SIMD3<Float>(0, 0, 0)
        public var end = SIMD3<Float>(0, 0, 0)
        public var opacity: Float = 0
    }

    public struct Head: Equatable, Sendable {
        /// The middle of the head.
        public var position = SIMD3<Float>(0, 0, 0)
        public var rotation = Rotation.none
        public var face = FaceShape.neutral
        public var opacity: Float = 0
    }

    /// Always the same number of each, in the same order, so whoever draws them
    /// can keep one object for each.
    public static let dotCount = Skeleton.dots.count
    public static let limbCount = Skeleton.lines.count + 2 * Skeleton.torsoFade.count + 1

    public internal(set) var dots: [Dot]
    public internal(set) var limbs: [Limb]
    public internal(set) var head: Head
}

/// Which joints get a dot, and which are joined by a line.
enum Skeleton {
    /// The nose is part of the head.
    static let dots = JointName.allCases.filter { $0 != .nose }

    static let lines: [(JointName, JointName)] = [
        (.leftShoulder, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]
    static let sides: [(shoulder: JointName, hip: JointName)] = [
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
    ]

    /// How strongly to draw each piece of the torso, from the top down, when
    /// there are no legs to stand on.
    static let torsoFade: [Float] = [1, 0.75, 0.45, 0.15]

    static let legs: [JointName] = [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
    static let hips: [JointName] = [.leftHip, .rightHip]
}

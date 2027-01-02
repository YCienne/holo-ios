/// The bones of a realistic figure that movement from a call turns.
///
/// A parent always comes before its children, because a child's turn is worked
/// out from its parent's. Left and right are the person's own.
public enum Bone: CaseIterable, Sendable {
    case spine, neck
    case leftUpperArm, leftLowerArm, rightUpperArm, rightLowerArm
    case leftUpperLeg, leftLowerLeg, rightUpperLeg, rightLowerLeg

    /// Nil for the bones that hang from the hips, which don't turn.
    public var parent: Bone? {
        switch self {
        case .spine, .leftUpperLeg, .rightUpperLeg: nil
        case .neck, .leftUpperArm, .rightUpperArm: .spine
        case .leftLowerArm: .leftUpperArm
        case .rightLowerArm: .rightUpperArm
        case .leftLowerLeg: .leftUpperLeg
        case .rightLowerLeg: .rightUpperLeg
        }
    }

    /// The bone points from the first joint to the second. Where there are two,
    /// it's the point halfway between them.
    fileprivate var ends: (from: [JointName], to: [JointName]) {
        switch self {
        case .spine: ([.leftHip, .rightHip], [.leftShoulder, .rightShoulder])
        case .neck: ([.leftShoulder, .rightShoulder], [.nose])
        case .leftUpperArm: ([.leftShoulder], [.leftElbow])
        case .leftLowerArm: ([.leftElbow], [.leftWrist])
        case .rightUpperArm: ([.rightShoulder], [.rightElbow])
        case .rightLowerArm: ([.rightElbow], [.rightWrist])
        case .leftUpperLeg: ([.leftHip], [.leftKnee])
        case .leftLowerLeg: ([.leftKnee], [.leftAnkle])
        case .rightUpperLeg: ([.rightHip], [.rightKnee])
        case .rightLowerLeg: ([.rightKnee], [.rightAnkle])
        }
    }
}

/// Where a figure's own joints are in its T-pose, in metres: y up, looking
/// along z, with its own left at positive x.
///
/// The nose has to be the real tip, in front of the neck. Someone upright has
/// their nose there too, so measuring from the middle of the head instead would
/// make the figure lean forward all the time.
public struct RestPose: Equatable, Sendable {
    private let directions: [Bone: SIMD3<Float>]

    /// Nil when a joint is missing, or two are in the same place.
    public init?(joints: [JointName: SIMD3<Float>]) {
        var directions: [Bone: SIMD3<Float>] = [:]
        for bone in Bone.allCases {
            guard let direction = Self.direction(of: bone, in: joints) else { return nil }
            directions[bone] = direction
        }
        self.directions = directions
    }

    /// Where the bone points in the T-pose, with length 1.
    public func direction(of bone: Bone) -> SIMD3<Float> {
        directions[bone] ?? SIMD3(0, 1, 0) // Every bone is there: see `init`.
    }

    fileprivate static func direction(of bone: Bone, in joints: [JointName: SIMD3<Float>]) -> SIMD3<Float>? {
        func middle(_ names: [JointName]) -> SIMD3<Float>? {
            let points = names.compactMap { joints[$0] }
            guard points.count == names.count else { return nil }
            return points.reduce(SIMD3(0, 0, 0), +) / Float(points.count)
        }
        guard let from = middle(bone.ends.from), let to = middle(bone.ends.to) else { return nil }
        let distance = length(to - from)
        guard distance.isFinite, distance > 1e-4 else { return nil }
        return (to - from) / distance
    }
}

/// Turns joint positions into bone rotations, as the web app's
/// `avatar/retarget.ts` does.
///
/// Only the directions between joints count, not the distances, so anyone's
/// movement fits a figure of any size. A direction doesn't say how far a bone
/// is twisted around itself, so that stays as it is in the T-pose.
public enum BodyPose {
    /// How far each bone is turned from its T-pose, seen from the room. Bones
    /// without two visible ends are left out, not guessed.
    public static func worldTurns(
        for joints: [JointName: Joint], rest: RestPose
    ) -> [Bone: SIMD4<Float>] {
        let visible = joints.filter { $0.value.isVisible }.mapValues(\.position)
        return Bone.allCases.reduce(into: [:]) { turns, bone in
            guard let direction = RestPose.direction(of: bone, in: visible) else { return }
            turns[bone] = Rotation.aim(rest.direction(of: bone), at: direction)
        }
    }

    /// The same turns, each relative to its parent bone.
    ///
    /// `world` holds how every bone is turned now, and gets the new turns. So a
    /// visible arm still fits a body whose own joints are hidden at the moment.
    public static func localTurns(
        for joints: [JointName: Joint], rest: RestPose, world: inout [Bone: SIMD4<Float>]
    ) -> [Bone: SIMD4<Float>] {
        let turns = worldTurns(for: joints, rest: rest)
        world.merge(turns) { $1 }
        return Dictionary(uniqueKeysWithValues: turns.map { bone, turn in
            (bone, localTurn(turn, of: bone, in: world))
        })
    }

    static func localTurn(_ turn: SIMD4<Float>, of bone: Bone, in world: [Bone: SIMD4<Float>]) -> SIMD4<Float> {
        let parent = bone.parent.flatMap { world[$0] } ?? Rotation.none
        return Rotation.combine(Rotation.inverse(parent), after: turn)
    }
}

/// Moves a realistic figure's body smoothly from frame to frame.
public struct BodyAnimator: Sendable {
    private let rest: RestPose
    private let relaxed: [Bone: SIMD4<Float>]
    private var local: [Bone: SIMD4<Float>]

    public init(rest: RestPose) {
        self.rest = rest
        relaxed = Self.relaxedTurns(rest)
        local = relaxed
    }

    /// Call once for each drawn frame, with the seconds since the last one.
    /// Gives every bone's turn relative to its parent.
    public mutating func update(with joints: [JointName: Joint], seconds: Float) -> [Bone: SIMD4<Float>] {
        let share = Smoothing.share(rate: Smoothing.movementRate, seconds: seconds)
        let targets = BodyPose.worldTurns(for: joints, rest: rest)
        var world: [Bone: SIMD4<Float>] = [:]
        // Parents first, so that a visible arm points the right way even while
        // the body under it is still moving.
        for bone in Bone.allCases {
            let relaxedTurn = relaxed[bone] ?? Rotation.none
            let target = targets[bone].map { BodyPose.localTurn($0, of: bone, in: world) } ?? relaxedTurn
            let turn = Rotation.blend(local[bone] ?? relaxedTurn, target, share)
            local[bone] = turn
            world[bone] = Rotation.combine(bone.parent.flatMap { world[$0] } ?? Rotation.none, after: turn)
        }
        return local
    }

    /// How a bone is when its joints are hidden: standing straight, with the
    /// arms down. The web app goes back to the T-pose, but arms straight out
    /// look broken on a realistic person.
    private static func relaxedTurns(_ rest: RestPose) -> [Bone: SIMD4<Float>] {
        var turns = Dictionary(uniqueKeysWithValues: Bone.allCases.map { ($0, Rotation.none) })
        // Slightly outwards, to keep the hands out of the legs.
        turns[.leftUpperArm] = Rotation.aim(rest.direction(of: .leftUpperArm), at: SIMD3(0.15, -1, 0))
        turns[.rightUpperArm] = Rotation.aim(rest.direction(of: .rightUpperArm), at: SIMD3(-0.15, -1, 0))
        return turns
    }
}

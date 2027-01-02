import Foundation
import HoloCore
import Testing

/// How far apart two rotations are, in radians. Unlike an arc cosine, this is
/// also exact for tiny angles.
private func angle(_ a: SIMD4<Float>?, _ b: SIMD4<Float> = Rotation.none) -> Float {
    guard let a else { return .infinity }
    let turn = Rotation.combine(Rotation.inverse(a), after: b)
    let sine = (turn.x * turn.x + turn.y * turn.y + turn.z * turn.z).squareRoot()
    return 2 * atan2(sine, abs(turn.w))
}

/// The web app's test avatar, so that both apps are tested with the same numbers.
private let webRest: [JointName: SIMD3<Float>] = [
    .nose: SIMD3(0, 1.45, 0.1),
    .leftShoulder: SIMD3(0.15, 1.3, 0), .rightShoulder: SIMD3(-0.15, 1.3, 0),
    .leftElbow: SIMD3(0.45, 1.3, 0), .rightElbow: SIMD3(-0.45, 1.3, 0),
    .leftWrist: SIMD3(0.7, 1.3, 0), .rightWrist: SIMD3(-0.7, 1.3, 0),
    .leftHip: SIMD3(0.1, 0.9, 0), .rightHip: SIMD3(-0.1, 0.9, 0),
    .leftKnee: SIMD3(0.1, 0.5, 0), .rightKnee: SIMD3(-0.1, 0.5, 0),
    .leftAnkle: SIMD3(0.1, 0.08, 0), .rightAnkle: SIMD3(-0.1, 0.08, 0),
]

/// The T-pose with some joints moved, and some hidden.
private func joints(
    _ moved: [JointName: SIMD3<Float>] = [:], hidden: Set<JointName> = []
) -> [JointName: Joint] {
    Dictionary(uniqueKeysWithValues: webRest.merging(moved) { $1 }.map { name, position in
        (name, Joint(position: position, visibility: hidden.contains(name) ? 0.1 : 1))
    })
}

@Suite("Joint positions to bone rotations")
struct BodyPoseTests {
    private let rest: RestPose

    init() throws {
        rest = try #require(RestPose(joints: webRest))
    }

    private func pose(_ joints: [JointName: Joint]) -> [Bone: SIMD4<Float>] {
        var world: [Bone: SIMD4<Float>] = [:]
        return BodyPose.localTurns(for: joints, rest: rest, world: &world)
    }

    // MARK: Carried over from the web app's retarget.test.ts

    @Test("Gives no rotation when the direction is unchanged")
    func sameDirection() {
        #expect(angle(Rotation.aim(SIMD3(1, 0, 0), at: SIMD3(6, 5, 0) - SIMD3(5, 5, 0))) < 1e-5)
    }

    @Test("Gives a 90-degree rotation, to the right side, when the direction turns by 90 degrees")
    func quarterTurn() {
        let turn = Rotation.aim(SIMD3(1, 0, 0), at: SIMD3(0, 1, 0))
        #expect(abs(angle(turn) - .pi / 2) < 1e-5)
        let missed = Rotation.apply(turn, to: SIMD3(1, 0, 0)) - SIMD3(0, 1, 0)
        #expect((missed * missed).sum() < 1e-10)
    }

    @Test("Returns no rotations when nothing is visible")
    func nothingVisible() {
        #expect(pose([:]).isEmpty)
        #expect(pose(joints(hidden: Set(JointName.allCases))).isEmpty)
    }

    @Test("Gives every bone no rotation at the exact rest pose")
    func restPose() {
        let pose = pose(joints())
        #expect(pose.count == Bone.allCases.count)
        #expect(pose.values.allSatisfy { angle($0) < 1e-4 })
    }

    @Test("Keeps the neck upright when the nose is in front of the shoulders, as on an upright person")
    func uprightNeck() {
        #expect(angle(pose(joints([.nose: SIMD3(0, 1.51, 0.14)]))[.neck]) < 0.05)
    }

    @Test("Tips the neck forward when the nose moves forward and down")
    func tippedNeck() throws {
        let neck = try #require(pose(joints([.nose: SIMD3(0, 1.4, 0.15)]))[.neck])
        let direction = Rotation.apply(neck, to: SIMD3(0, 1, 0))
        #expect(direction.z > 0.1) // Towards the viewer.
        #expect(abs(direction.x) < 1e-5)
    }

    @Test("Leaves out a lower leg with a hidden ankle, instead of guessing")
    func hiddenAnkle() {
        let pose = pose(joints(hidden: [.leftAnkle]))
        #expect(pose[.leftUpperLeg] != nil)
        #expect(pose[.leftLowerLeg] == nil)
    }

    @Test("Gives the lower arm no turn of its own when the whole arm swings")
    func straightArm() {
        let pose = pose(joints([.leftElbow: SIMD3(0.15, 1, 0), .leftWrist: SIMD3(0.15, 0.75, 0)]))
        #expect(angle(pose[.leftUpperArm]) > 0.1)
        #expect(angle(pose[.leftLowerArm]) < 1e-4)
    }

    @Test("Gives the lower arm a 90-degree turn when only the elbow bends")
    func bentElbow() {
        let pose = pose(joints([.leftWrist: SIMD3(0.45, 1.05, 0)]))
        #expect(angle(pose[.leftUpperArm]) < 1e-4)
        #expect(abs(angle(pose[.leftLowerArm]) - .pi / 2) < 0.005)
    }

    @Test("Fits a visible arm to the last known turn of a hidden body")
    func hiddenBody() throws {
        let leaning: [JointName: SIMD3<Float>] = [
            .leftShoulder: SIMD3(0.15, 1.3, 0.3), .rightShoulder: SIMD3(-0.15, 1.3, 0.3), .leftElbow: SIMD3(0.45, 1.3, 0.3),
        ]
        var world: [Bone: SIMD4<Float>] = [:]
        _ = BodyPose.localTurns(for: joints(leaning), rest: rest, world: &world)
        let spine = try #require(world[.spine])
        #expect(angle(spine) > 0.1)

        let hidden = joints(leaning, hidden: [.leftHip, .rightHip])
        let arm = BodyPose.localTurns(for: hidden, rest: rest, world: &world)[.leftUpperArm]
        #expect(angle(arm, Rotation.inverse(spine)) < 1e-4)
        #expect(angle(arm) > 0.1)
    }

    // MARK: Only in this app

    @Test("Turns the right way round for opposite directions, and ignores ones without a length", arguments: [
        SIMD3<Float>(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1), SIMD3(-0.3, 0.5, 0.2),
    ])
    func oppositeDirection(direction: SIMD3<Float>) {
        let missed = Rotation.apply(Rotation.aim(direction, at: -direction), to: direction) + direction
        #expect((missed * missed).sum() < 1e-8)
        #expect(Rotation.aim(direction, at: SIMD3(0, 0, 0)) == Rotation.none)
    }

    @Test("Needs every joint of the figure, each in its own place")
    func incompleteRest() {
        #expect(RestPose(joints: webRest.filter { $0.key != .nose }) == nil)
        #expect(RestPose(joints: webRest.merging([.leftWrist: SIMD3(0.45, 1.3, 0)]) { $1 }) == nil)
    }

    @Test("Points every bone the same way for a person of another size")
    func otherSize() {
        let moved: [JointName: SIMD3<Float>] = [.leftElbow: SIMD3(0.3, 1.1, 0.1), .leftWrist: SIMD3(0.3, 1.3, 0.3)]
        let small = joints(moved).mapValues { Joint(position: $0.position * 0.6, visibility: 1) }
        let (a, b) = (pose(joints(moved)), pose(small))
        #expect(Set(a.keys) == Set(Bone.allCases))
        #expect(Set(b.keys) == Set(Bone.allCases))
        #expect(Bone.allCases.allSatisfy { angle(a[$0], b[$0] ?? .zero) < 1e-3 })
    }
}

@Suite("Moving a realistic body")
struct BodyAnimatorTests {
    private let rest: RestPose

    init() throws {
        rest = try #require(RestPose(joints: webRest))
    }

    private func settle(_ animator: inout BodyAnimator, _ joints: [JointName: Joint]) -> [Bone: SIMD4<Float>] {
        var turns: [Bone: SIMD4<Float>] = [:]
        for _ in 0..<60 { turns = animator.update(with: joints, seconds: 1 / 60) }
        return turns
    }

    /// Where a bone points in the room, after all the turns above it.
    private func direction(of bone: Bone, _ turns: [Bone: SIMD4<Float>]) -> SIMD3<Float> {
        var direction = rest.direction(of: bone)
        var next: Bone? = bone
        while let current = next {
            direction = Rotation.apply(turns[current] ?? Rotation.none, to: direction)
            next = current.parent
        }
        return direction
    }

    @Test("Stands straight with the arms down before anything arrives")
    func relaxed() {
        var animator = BodyAnimator(rest: rest)
        let turns = animator.update(with: [:], seconds: 1 / 60)
        #expect(turns.count == Bone.allCases.count)
        for bone in [Bone.leftUpperArm, .leftLowerArm, .rightUpperArm, .rightLowerArm] {
            #expect(direction(of: bone, turns).y < -0.95)
        }
        // Away from the body, each to its own side.
        #expect(direction(of: .leftLowerArm, turns).x > 0.05)
        #expect(direction(of: .rightLowerArm, turns).x < -0.05)
        for bone in [Bone.spine, .neck, .leftUpperLeg, .leftLowerLeg, .rightUpperLeg, .rightLowerLeg] {
            #expect(angle(turns[bone]) < 1e-4)
        }
    }

    @Test("Follows the joints, and lets a hidden arm down again")
    func followsAndRelaxes() {
        var animator = BodyAnimator(rest: rest)
        let raised = joints([.leftElbow: SIMD3(0.15, 1.6, 0), .leftWrist: SIMD3(0.15, 1.85, 0)])
        let up = settle(&animator, raised)
        #expect(direction(of: .leftUpperArm, up).y > 0.999)
        #expect(direction(of: .leftLowerArm, up).y > 0.999)

        let hidden = joints(hidden: [.leftElbow, .leftWrist])
        // Not in one jump.
        #expect(direction(of: .leftUpperArm, animator.update(with: hidden, seconds: 1 / 60)).y > 0)
        #expect(direction(of: .leftUpperArm, settle(&animator, hidden)).y < -0.95)
    }

    @Test("Points a visible arm the right way while the body leans")
    func leaningBody() {
        var animator = BodyAnimator(rest: rest)
        let leaning = joints([
            .leftShoulder: SIMD3(0.15, 1.3, 0.3), .rightShoulder: SIMD3(-0.15, 1.3, 0.3),
            .leftElbow: SIMD3(0.15, 1.6, 0.3), .leftWrist: SIMD3(0.15, 1.85, 0.3),
        ])
        #expect(direction(of: .leftLowerArm, settle(&animator, leaning)).y > 0.999)
    }

    @Test("Keeps hidden legs standing still")
    func hiddenLegs() {
        var animator = BodyAnimator(rest: rest)
        let seated = joints(
            [.leftKnee: SIMD3(0.1, 0.9, 0.4), .rightKnee: SIMD3(-0.1, 0.9, 0.4)],
            hidden: [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
        )
        let turns = settle(&animator, seated)
        for bone in [Bone.leftUpperLeg, .leftLowerLeg, .rightUpperLeg, .rightLowerLeg] {
            #expect(angle(turns[bone]) < 1e-4)
        }
    }
}

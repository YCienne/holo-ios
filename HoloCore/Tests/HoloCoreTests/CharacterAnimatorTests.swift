import HoloCore
import Testing

@Suite("Moving a realistic face and head")
struct CharacterAnimatorTests {
    private static let drawInterval = 1000.0 / 60
    private let turned = Rotation.around(SIMD3(0, 1, 0), by: 0.6)
    private var animator: CharacterAnimator

    init() throws {
        let rest = try #require(RestPose(joints: [
            .nose: SIMD3(0, 1.45, 0.1),
            .leftShoulder: SIMD3(0.15, 1.3, 0), .rightShoulder: SIMD3(-0.15, 1.3, 0),
            .leftElbow: SIMD3(0.45, 1.3, 0), .rightElbow: SIMD3(-0.45, 1.3, 0),
            .leftWrist: SIMD3(0.7, 1.3, 0), .rightWrist: SIMD3(-0.7, 1.3, 0),
            .leftHip: SIMD3(0.1, 0.9, 0), .rightHip: SIMD3(-0.1, 0.9, 0),
            .leftKnee: SIMD3(0.1, 0.5, 0), .rightKnee: SIMD3(-0.1, 0.5, 0),
            .leftAnkle: SIMD3(0.1, 0.08, 0), .rightAnkle: SIMD3(-0.1, 0.08, 0),
        ]))
        animator = CharacterAnimator(rest: rest, shapes: ["jawOpen", "eyeBlinkLeft", "mouthSmileLeft"])
    }

    private func frame(
        head: SIMD4<Float> = Rotation.none, face: [String: Float] = ["jawOpen": 0], joints: [JointName: Joint] = [:]
    ) -> PoseFrame {
        PoseFrame(seq: 0, time: 0, head: head, face: face, joints: joints)
    }

    /// Shows a new frame like `frame` each time, for a second.
    private func settle(
        _ animator: inout CharacterAnimator, _ frame: PoseFrame, from start: Double = 0
    ) -> CharacterPose {
        var frame = frame
        var pose = animator.update(with: frame, at: start)
        for now in stride(from: start, to: start + 1000, by: Self.drawInterval) {
            frame.seq += 1
            pose = animator.update(with: frame, at: now)
        }
        return pose
    }

    private func isClose(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Bool {
        // A rotation and its negative are the same turn.
        abs(abs((a * b).sum()) - 1) < 1e-5
    }

    // MARK: Carried over from the web app's faceDriver.test.ts

    @Test("Turns the head as it was seen, without adding the neck's turn to it")
    func headInTheRoom() throws {
        var animator = animator
        // Leaning far forward, so that the spine and neck are turned as well.
        let leaning = PoseFrame.resting.joints.mapValues { joint in
            Joint(position: Rotation.apply(Rotation.around(SIMD3(1, 0, 0), by: 0.7), to: joint.position), visibility: 1)
        }
        let pose = settle(&animator, frame(head: turned, joints: leaning))
        let spine = try #require(pose.bones[.spine]), neck = try #require(pose.bones[.neck])
        #expect(!isClose(spine, Rotation.none))
        #expect(!isClose(pose.head, turned))
        #expect(isClose(Rotation.combine(Rotation.combine(spine, after: neck), after: pose.head), turned))
    }

    @Test("Eases the head and face back to neutral when no face is found")
    func lostFace() {
        var animator = animator
        let found = settle(&animator, frame(head: turned, face: ["jawOpen": 0.7]))
        #expect(isClose(found.head, turned))
        #expect(abs((found.face["jawOpen"] ?? 0) - 0.7) < 0.001)

        // `head` is still sent, but means nothing without a face.
        let lost = frame(head: turned, face: [:])
        let next = animator.update(with: lost, at: 1000)
        #expect((next.face["jawOpen"] ?? 0) > 0.2) // Not in one jump.
        let neutral = settle(&animator, lost, from: 1000)
        #expect(isClose(neutral.head, Rotation.none))
        #expect(neutral.face.values.allSatisfy { $0 < 0.001 })
    }

    // MARK: Only in this app

    @Test("Moves only the shapes the figure has, and keeps them from 0 to 1")
    func knownShapes() {
        var animator = animator
        let pose = settle(&animator, frame(face: ["jawOpen": 40, "mouthSmileLeft": -3, "notAShape": 1]))
        #expect(Set(pose.face.keys) == ["jawOpen", "eyeBlinkLeft", "mouthSmileLeft"])
        #expect(abs((pose.face["jawOpen"] ?? 0) - 1) < 0.001)
        #expect(pose.face["mouthSmileLeft"] == 0)
    }

    @Test("Closes the eye fully at the score trackers give a closed eye")
    func closesEyes() {
        var animator = animator
        let pose = settle(&animator, frame(face: ["eyeBlinkLeft": 0.8, "jawOpen": 0.8]))
        #expect(abs((pose.face["eyeBlinkLeft"] ?? 0) - 1) < 0.001)
        #expect(abs((pose.face["jawOpen"] ?? 0) - 0.8) < 0.001)
    }

    @Test("Holds the body, rests the face and breathes when nothing new arrives")
    func idles() throws {
        var animator = animator
        var raised = PoseFrame.resting.joints
        raised[.leftElbow] = Joint(position: SIMD3(0.18, 0.8, 0), visibility: 1)
        let last = frame(head: turned, face: ["jawOpen": 0.7], joints: raised)
        let moving = settle(&animator, last)
        #expect(!animator.isIdle)

        // Nothing at all, as while a new connection replaces a lost one.
        var poses: [CharacterPose] = []
        for now in stride(from: 1000, to: 6000, by: Self.drawInterval) { poses.append(animator.update(with: nil, at: now)) }
        #expect(animator.isIdle)
        let idle = try #require(poses.last)
        #expect(isClose(try #require(idle.bones[.leftUpperArm]), try #require(moving.bones[.leftUpperArm])))
        #expect(isClose(idle.head, Rotation.none))
        #expect((idle.face["jawOpen"] ?? 1) < 0.001)
        let leans = poses.compactMap { $0.bones[.spine]?.x }
        #expect((leans.max() ?? 0) - (leans.min() ?? 0) > 0.015)
    }

    @Test("Starts in the pose they are in")
    func startsInPose() {
        var animator = animator
        let pose = animator.update(with: frame(head: turned, face: ["jawOpen": 0.7]), at: 5000)
        #expect(isClose(pose.head, turned))
        #expect(abs((pose.face["jawOpen"] ?? 0) - 0.7) < 0.001)
    }

    @Test("Stands neutral before anything has arrived")
    func nothingYet() {
        var animator = animator
        let pose = animator.update(with: nil, at: 0)
        #expect(pose.bones.count == Bone.allCases.count)
        #expect(pose.head == Rotation.none)
        #expect(pose.face.values.allSatisfy { $0 == 0 })
    }
}

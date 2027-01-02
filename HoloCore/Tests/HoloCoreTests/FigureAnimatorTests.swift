import HoloCore
import Testing

@Suite("The figure")
struct FigureAnimatorTests {
    private static let drawInterval = 1000.0 / 60

    private func frame(
        _ seq: Int = 1,
        without hidden: Set<JointName> = [],
        face: [String: Float] = ["jawOpen": 0],
        head: SIMD4<Float> = Rotation.none
    ) -> PoseFrame {
        var frame = PoseFrame.resting
        frame.seq = seq
        frame.face = face
        frame.head = head
        frame.joints = frame.joints.filter { !hidden.contains($0.key) }
        return frame
    }

    private static let legs: Set<JointName> = [.leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
    private static let belowWaist = legs.union([.leftHip, .rightHip])

    /// Shows a new frame like `frame` each time, for two seconds.
    private func settle(_ animator: inout FigureAnimator, _ frame: PoseFrame, from start: Double = 0) -> FigurePose {
        var frame = frame
        var pose = animator.update(with: frame, at: start)
        for now in stride(from: start, to: start + 2000, by: Self.drawInterval) {
            frame.seq += 1
            pose = animator.update(with: frame, at: now)
        }
        return pose
    }

    private func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        ((a - b) * (a - b)).sum().squareRoot()
    }

    /// Everything drawn clearly enough to see.
    private func visibleHeights(_ pose: FigurePose, over opacity: Float = 0.5) -> [Float] {
        pose.dots.filter { $0.opacity > opacity }.map(\.position.y)
            + pose.limbs.filter { $0.opacity > opacity }.flatMap { [$0.start.y, $0.end.y] }
    }

    @Test("Always has the same number of parts")
    func partCounts() {
        var animator = FigureAnimator()
        for shown in [nil, frame(), frame(2, without: Set(JointName.allCases))] {
            let pose = animator.update(with: shown, at: 0)
            #expect(pose.dots.count == FigurePose.dotCount)
            #expect(pose.limbs.count == FigurePose.limbCount)
        }
    }

    @Test("Stands with its feet on the floor, and its head at a real height")
    func standsOnFloor() {
        var animator = FigureAnimator()
        let pose = animator.update(with: frame(), at: 0)
        let heights = visibleHeights(pose)
        #expect(abs((heights.min() ?? 0) - 0.07) < 0.01)
        #expect(pose.head.position.y > 1.5 && pose.head.position.y < 1.7)
        #expect(pose.head.opacity > 0.99)
    }

    @Test("Comes down when they crouch, and the feet stay on the floor")
    func crouches() {
        var animator = FigureAnimator()
        let standing = settle(&animator, frame())
        var crouching = frame()
        for name in [JointName.leftAnkle, .rightAnkle] { crouching.joints[name]?.position.y = -0.4 }
        let pose = settle(&animator, crouching, from: 2000)
        #expect(standing.head.position.y - pose.head.position.y > 0.4)
        #expect(abs((visibleHeights(pose).min() ?? 0) - 0.07) < 0.01)
    }

    @Test("Without legs, floats from the waist up at the same height, fading out below")
    func withoutLegs() {
        var animator = FigureAnimator()
        let whole = settle(&animator, frame())
        let pose = settle(&animator, frame(without: Self.belowWaist), from: 2000)
        #expect(abs(whole.head.position.y - pose.head.position.y) < 0.01)
        // Nothing below the hands, which hang just under the waist.
        #expect((visibleHeights(pose).min() ?? 0) > 0.85)

        // Each piece of the torso is fainter than the one above it.
        let torso = pose.limbs.filter { $0.opacity > 0.01 && $0.start.y > $0.end.y && $0.start.x > 0.05 && $0.end.x < 0.19 }
        #expect(zip(torso, torso.dropFirst()).allSatisfy { $0.opacity > $1.opacity })
        #expect(torso.count == 4)
    }

    @Test("Estimates the height of someone whose legs were never seen")
    func neverSawLegs() {
        var animator = FigureAnimator()
        let pose = animator.update(with: frame(without: Self.belowWaist), at: 0)
        #expect(pose.head.position.y > 1.45 && pose.head.position.y < 1.75)
    }

    @Test("Shows only a head when only a face is sent, as a phone does")
    func onlyFace() {
        var animator = FigureAnimator()
        let pose = animator.update(with: frame(without: Set(JointName.allCases)), at: 0)
        #expect(pose.head.opacity > 0.99)
        #expect(pose.head.position.y > 1.5)
        #expect(pose.dots.allSatisfy { $0.opacity == 0 })
        #expect(pose.limbs.allSatisfy { $0.opacity == 0 })
    }

    @Test("Fades a hidden joint out, without moving it, and brings it back in place")
    func hidesJoint() {
        var animator = FigureAnimator()
        _ = settle(&animator, frame())
        let wrist = 4 // In the order of JointName, without the nose.
        let shown = animator.update(with: frame(200), at: 2000).dots[wrist]
        #expect(shown.opacity > 0.99)

        var hidden = frame()
        hidden.joints[.leftWrist] = Joint(position: SIMD3(5, 5, 5), visibility: 0.4)
        var pose = settle(&animator, hidden, from: 2000)
        #expect(pose.dots[wrist].opacity < 0.01)
        #expect(distance(pose.dots[wrist].position, shown.position) < 0.001)

        var back = frame(900)
        back.joints[.leftWrist] = Joint(position: SIMD3(0.5, 0.5, 0), visibility: 1)
        pose = animator.update(with: back, at: 4010)
        #expect(pose.dots[wrist].position.x == 0.5)
    }

    @Test("Turns the head, and eases back when the face is lost")
    func turnsHead() {
        var animator = FigureAnimator()
        let turn = Rotation.around(SIMD3(0, 1, 0), by: 0.5)
        #expect(abs(settle(&animator, frame(head: turn)).head.rotation.y - turn.y) < 0.001)
        // `head` is still sent, but means nothing without a face.
        #expect(abs(settle(&animator, frame(face: [:], head: turn), from: 2000).head.rotation.y) < 0.001)
    }

    @Test("Moves the eyes and mouth with the scores")
    func movesFace() {
        #expect(FaceShape(scores: [:]) == .neutral)
        let face = FaceShape(scores: [
            "eyeBlinkLeft": 0.8, "jawOpen": 0.6, "mouthSmileLeft": 0.5, "mouthSmileRight": 0.5,
            "eyeLookOutLeft": 1, "eyeLookInRight": 1, "eyeLookUpLeft": 0.5, "eyeLookUpRight": 0.5,
        ])
        #expect(face.leftEyeOpen == 0)
        #expect(face.rightEyeOpen == 1)
        #expect(face.mouthOpen == 0.6)
        #expect(face.smile == 0.5)
        #expect(face.gaze == SIMD2(1, 0.5))
        #expect(FaceShape(scores: ["jawOpen": 40]).mouthOpen == 1)
    }

    @Test("Breathes when nothing new arrives, instead of freezing")
    func idles() {
        var animator = FigureAnimator()
        let still = frame()
        let start = animator.update(with: still, at: 0)
        _ = animator.update(with: still, at: 900)
        #expect(!animator.isIdle)

        var poses: [FigurePose] = []
        for now in stride(from: 1000, to: 6000, by: Self.drawInterval) {
            poses.append(animator.update(with: still, at: now))
        }
        #expect(animator.isIdle)
        let leans = poses.map(\.head.position.z)
        #expect((leans.max() ?? 0) - (leans.min() ?? 0) > 0.01)
        // The feet don't move.
        for ankle in [FigurePose.dotCount - 2, FigurePose.dotCount - 1] {
            #expect(poses.allSatisfy { distance($0.dots[ankle].position, start.dots[ankle].position) < 0.001 })
        }

        _ = animator.update(with: frame(2), at: 6001)
        #expect(!animator.isIdle)
    }

    @Test("Holds the last pose while a new connection has nothing to show yet")
    func holdsPose() {
        var animator = FigureAnimator()
        let turn = Rotation.around(SIMD3(0, 1, 0), by: 0.5)
        let before = settle(&animator, frame(head: turn))
        let after = animator.update(with: nil, at: 2010)
        #expect(abs(after.head.rotation.y - before.head.rotation.y) < 0.001)
    }

    @Test("Stands and breathes before anything has arrived")
    func beforeFirstFrame() {
        var animator = FigureAnimator()
        let pose = animator.update(with: nil, at: 0)
        #expect(animator.isIdle)
        #expect(pose.head.opacity > 0.99)
    }
}

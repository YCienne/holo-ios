import HoloCore
import Testing

private func isClose(_ a: SIMD3<Float>?, _ b: SIMD3<Float>) -> Bool {
    guard let a else { return false }
    return ((a - b) * (a - b)).sum() < 1e-6
}

@Suite("Reading our own body")
struct BodyReadingTests {
    /// Someone two metres in front of a camera that looks along -z, facing it,
    /// with their left hand out to their left and a little forward.
    private let positions: [JointName: SIMD3<Float>] = [
        .leftHip: SIMD3(0.1, 0, -2), .rightHip: SIMD3(-0.1, 0, -2),
        .leftShoulder: SIMD3(0.18, 0.5, -2), .rightShoulder: SIMD3(-0.18, 0.5, -2),
        .leftWrist: SIMD3(0.6, 0.5, -1.8), .leftKnee: SIMD3(0.1, -0.4, -2),
    ]
    private var sure: [JointName: Float] { positions.mapValues { _ in 0.9 }.merging([.nose: 0.9]) { $1 } }

    private func read(_ move: (SIMD3<Float>) -> SIMD3<Float> = { $0 }, head: SIMD4<Float> = Rotation.none) -> [JointName: Joint] {
        BodyReading.joints(
            positions.mapValues(move), headCentre: move(SIMD3(0, 0.7, -2)), confidence: sure, head: head
        )
    }

    @Test("Measures from the hips, with z towards the camera and their left on positive x")
    func axes() {
        let joints = read()
        #expect(isClose(joints[.leftWrist]?.position, SIMD3(0.6, 0.5, 0.2)))
        #expect(isClose(joints[.rightShoulder]?.position, SIMD3(-0.18, 0.5, 0)))
        #expect(isClose(joints[.leftKnee]?.position, SIMD3(0.1, -0.4, 0)))
    }

    @Test("Gives the same pose whichever way the tracker's own axes point")
    func otherAxes() {
        let turn = Rotation.around(SIMD3(0, 1, 0), by: .pi)
        let joints = read { Rotation.apply(turn, to: $0) }
        #expect(isClose(joints[.leftWrist]?.position, SIMD3(0.6, 0.5, 0.2)))
    }

    @Test("Puts the nose in front of the head, where it's looking")
    func nose() {
        #expect(isClose(read()[.nose]?.position, SIMD3(0, 0.67, 0.11)))
        let left = Rotation.around(SIMD3(0, 1, 0), by: .pi / 2)
        #expect(isClose(read(head: left)[.nose]?.position, SIMD3(0.11, 0.67, 0)))
    }

    @Test("Hides joints the tracker isn't sure of, and leaves out ones it never saw")
    func confidence() throws {
        let joints = BodyReading.joints(
            positions, headCentre: nil, confidence: [.leftHip: 0.9, .rightHip: 0.3, .leftKnee: 0.2], head: Rotation.none
        )
        #expect(try #require(joints[.leftHip]).isVisible)
        #expect(try #require(joints[.rightHip]).isVisible)
        #expect(try !#require(joints[.leftKnee]).isVisible)
        #expect(joints[.leftWrist] == nil)
        #expect(joints[.nose] == nil)
    }

    @Test("Gives nothing without hips, or for broken numbers")
    func unusable() {
        #expect(BodyReading.joints([.leftHip: SIMD3(0, 0, -2)], headCentre: nil, confidence: sure, head: Rotation.none).isEmpty)
        #expect(read { _ in SIMD3(.nan, .nan, .nan) }.isEmpty)
    }

    @Test("Leaves out the knees and ankles, and keeps the hips")
    func withoutLegs() {
        let joints = BodyReading.withoutLegs(read())
        #expect(joints[.leftKnee] == nil)
        #expect(joints[.leftHip] != nil && joints[.leftWrist] != nil)
    }

    @Test("Tells which way the head is turned from the nose and ears")
    func headTurn() throws {
        // In the picture, the left ear of someone facing the camera is on the right.
        let (left, right) = (SIMD2<Float>(0.55, 0.5), SIMD2<Float>(0.45, 0.5))
        let ahead = try #require(BodyReading.headTurn(nose: SIMD2(0.5, 0.48), leftEar: left, rightEar: right))
        #expect(abs(ahead.y) < 1e-4)
        let toTheirLeft = try #require(BodyReading.headTurn(nose: SIMD2(0.54, 0.48), leftEar: left, rightEar: right))
        #expect(Rotation.apply(toTheirLeft, to: SIMD3(0, 0, 1)).x > 0.3)
        #expect(BodyReading.headTurn(nose: left, leftEar: left, rightEar: left) == nil)
    }
}

@Suite("Close or far")
struct DistanceChooserTests {
    @Test("Switches at about a metre, and not back and forth")
    func switches() {
        var chooser = DistanceChooser()
        func after(_ distance: Float?) -> Bool {
            chooser.update(distance: distance)
            return chooser.isFar
        }
        let answers = [0.5, 1.05, 1.2, 0.95, 1.05, nil, .nan, 0.8, 1.0].map(after)
        #expect(answers == [false, false, true, true, true, true, true, false, false])
    }
}

@Suite("Our face from far away")
struct FaceKeeperTests {
    private let calm = FaceReading(
        head: Rotation.none, scores: ["jawOpen": 0.05, "eyeBlinkLeft": 0.05, "eyeBlinkRight": 0.05, "mouthSmileLeft": 0.4]
    )

    private func far(
        _ keeper: inout FaceKeeper, _ seen: FaceReading = .notFound, turn: SIMD4<Float>? = nil,
        body: Bool = true, loudness: Float = 0, at now: Double
    ) -> FaceReading {
        keeper.face(seen, headTurn: turn, isFar: true, isBodySeen: body, loudness: loudness, at: now)
    }

    private func close(_ keeper: inout FaceKeeper, _ seen: FaceReading) -> FaceReading {
        keeper.face(seen, headTurn: nil, isFar: false, isBodySeen: true, loudness: 0.5, at: 0)
    }

    @Test("Passes on what the camera sees when we are close")
    func passesOn() {
        var keeper = FaceKeeper()
        #expect(close(&keeper, calm) == calm)
        #expect(close(&keeper, .notFound) == .notFound)
    }

    @Test("Keeps the best close-up face, and not one in the middle of a blink or a word")
    func keepsBest() {
        var keeper = FaceKeeper()
        _ = close(&keeper, calm)
        var talking = calm
        talking.scores["jawOpen"] = 0.7
        talking.scores["mouthSmileLeft"] = 0
        _ = close(&keeper, talking)
        var away = calm
        away.head = Rotation.around(SIMD3(0, 1, 0), by: 1)
        away.scores["mouthSmileLeft"] = 0.9
        _ = close(&keeper, away)
        #expect(far(&keeper, at: 10).scores["mouthSmileLeft"] == 0.4)
    }

    @Test("Makes nothing up without a close-up face, or with nobody there")
    func nothingToShow() {
        var keeper = FaceKeeper()
        #expect(far(&keeper, at: 0) == .notFound)
        _ = close(&keeper, calm)
        #expect(far(&keeper, body: false, at: 10) == .notFound)
    }

    @Test("Opens the mouth with the voice, and closes it in silence")
    func voice() {
        var keeper = FaceKeeper()
        _ = close(&keeper, calm)
        var jaw: Float = 0
        for step in 1...10 { jaw = far(&keeper, loudness: 0.15, at: Double(step) * 33).scores["jawOpen"] ?? 0 }
        #expect(jaw > 0.3 && jaw <= 0.6)
        for step in 11...30 { jaw = far(&keeper, loudness: 0.005, at: Double(step) * 33).scores["jawOpen"] ?? 1 }
        #expect(jaw < 0.02)
    }

    @Test("Blinks now and then, with both eyes")
    func blinks() {
        var keeper = FaceKeeper()
        _ = close(&keeper, calm)
        var closings = 0
        var wasClosed = false
        for now in stride(from: 0.0, to: 20_000, by: 33) {
            let scores = far(&keeper, at: now).scores
            #expect(scores["eyeBlinkLeft"] == scores["eyeBlinkRight"])
            let isClosed = (scores["eyeBlinkLeft"] ?? 0) > 0.7
            if isClosed, !wasClosed { closings += 1 }
            wasClosed = isClosed
        }
        #expect((4...6).contains(closings))
    }

    @Test("Turns with the head, seen by either tracker")
    func head() {
        var keeper = FaceKeeper()
        _ = close(&keeper, calm)
        let turn = Rotation.around(SIMD3(0, 1, 0), by: 0.5)
        var seen = calm
        seen.head = turn
        #expect(far(&keeper, seen, at: 0).head == turn)
        var head = Rotation.none
        for step in 1...60 { head = far(&keeper, turn: Rotation.around(SIMD3(0, 1, 0), by: -0.5), at: Double(step) * 33).head }
        #expect(Rotation.apply(head, to: SIMD3(0, 0, 1)).x < -0.4)
    }
}

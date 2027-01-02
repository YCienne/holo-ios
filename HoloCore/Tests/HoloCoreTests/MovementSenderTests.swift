import Foundation
import HoloCore
import Testing

@Suite("Sending movement")
struct MovementSenderTests {
    private let face = FaceReading(head: Rotation.none, scores: ["jawOpen": 0.5])

    /// Offers 60 frames a second, as ARKit does, and returns what would be sent.
    private func offer(_ sender: inout MovementSender, from start: Double, seconds: Double) throws -> [PoseFrame] {
        try (0..<Int(seconds * 60)).compactMap { index in
            try sender.message(at: start + Double(index) * 1000 / 60) { face }.map { try PoseFrame(parsing: $0) }
        }
    }

    // MARK: Hologram off stops at the source (CLAUDE.md, rule 2)

    @Test("Sends nothing at all while the hologram is off")
    func hologramOff() throws {
        var sender = MovementSender()
        let before = try offer(&sender, from: 0, seconds: 1)
        #expect(!before.isEmpty)

        sender.hologram = .off
        #expect(try offer(&sender, from: 1000, seconds: 10).isEmpty)

        sender.hologram = .on
        let after = try offer(&sender, from: 11_000, seconds: 1)
        #expect(!after.isEmpty)
        // `seq` keeps counting, or the other side would drop the new frames.
        #expect(after.first?.seq == (before.last?.seq ?? 0) + 1)
        // Nothing from before or during the pause is sent late.
        #expect(after.allSatisfy { $0.time >= 11_000 })
    }

    @Test("Sends nothing when the hologram was never on")
    func neverOn() throws {
        var sender = MovementSender()
        sender.hologram = .off
        #expect(try offer(&sender, from: 0, seconds: 5).isEmpty)
    }

    @Test("Sends about 30 frames a second, numbered without gaps")
    func rate() throws {
        var sender = MovementSender()
        let sent = try offer(&sender, from: 0, seconds: 10)
        #expect((297...301).contains(sent.count))
        #expect(sent.map(\.seq) == Array(0..<sent.count))
    }

    @Test("Sends nearly every frame of a camera that is no faster than the limit", arguments: [0.0, 2, 4])
    func sameSpeedCamera(jitter: Double) throws {
        var sender = MovementSender()
        let sent = try times(30, jitter: jitter).filter { try sender.message(at: $0) { face } != nil }.count
        #expect(sent >= 298)
    }

    @Test("Only reads the face for frames that are sent")
    func readsOnlyWhatItSends() throws {
        var sender = MovementSender()
        var reads = 0, sent = 0
        for time in times(60) where try sender.message(at: time, reading: { reads += 1; return face }) != nil { sent += 1 }
        #expect(reads == sent)

        sender.hologram = .off
        for time in times(60) { _ = try sender.message(at: 20_000 + time) { reads += 1; return face } }
        #expect(reads == sent)
    }

    // MARK: Carried over from the web app's createFrameLimiter.test.ts

    private func times(_ perSecond: Int, jitter: Double = 0) -> [Double] {
        (0..<perSecond * 10).map { Double($0) * 1000 / Double(perSecond) + ($0.isMultiple(of: 2) ? jitter : -jitter) }
    }

    private func countSent(_ times: [Double]) -> Int {
        var limiter = FrameLimiter(perSecond: 15)
        return times.filter { limiter.allows($0) }.count
    }

    @Test("Brings faster updates down to about 15, also when they are uneven")
    func limits() {
        for times in [times(30), times(30, jitter: 5), times(24)] {
            #expect((147...151).contains(countSent(times)))
        }
    }

    @Test("Sends every frame when they are already slower than the limit")
    func slower() {
        #expect(countSent(times(10)) == 100)
    }

    @Test("Doesn't send a burst after a gap")
    func afterGap() {
        var limiter = FrameLimiter(perSecond: 15)
        let allowed = [0, 5000, 5033].map { limiter.allows($0) }
        #expect(allowed == [true, true, false])
    }

    // MARK: Carried over from the web app's packPoseFrame.test.ts

    @Test("Makes a message that reads back as the same frame")
    func roundTrip() throws {
        let frame = PoseFrame(
            seq: 7, time: 1234.5, head: Rotation.none, face: ["jawOpen": 0.5],
            joints: [.nose: Joint(position: SIMD3(0, 0, 0), visibility: 1)]
        )
        #expect(try PoseFrame(parsing: frame.encoded()) == frame)
    }

    @Test("Rounds every number as the protocol says")
    func rounds() throws {
        let frame = PoseFrame(
            seq: 1042,
            time: 34733.4499,
            head: SIMD4(0.0212345678, -0.1123456789, 0.00004, 0.9934567891),
            face: ["jawOpen": 0.4149999916553497, "eyeBlinkLeft": 2.1345e-7],
            joints: [.leftElbow: Joint(position: SIMD3(0.2914567, -0.2233, 0.0506), visibility: 0.9345678)]
        )
        #expect(try frame.encoded() == #"{"face":{"eyeBlinkLeft":0,"jawOpen":0.41},"#
            + #""head":[0.0212,-0.1123,0,0.9935],"#
            + #""joints":{"leftElbow":{"visibility":0.93,"x":0.291,"y":-0.223,"z":0.051}},"#
            + #""seq":1042,"t":34733.4,"type":"pose"}"#)
    }

    @Test("Survives a number that JSON can't write")
    func notFinite() throws {
        var frame = PoseFrame.resting
        frame.face = ["jawOpen": .nan]
        #expect(try PoseFrame(parsing: frame.encoded()).face == ["jawOpen": 0])
    }
}

@Suite("Our own face")
struct FaceReadingTests {
    private func isClose(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Bool {
        // A rotation and its negative are the same turn.
        abs(abs((a * b).sum()) - 1) < 1e-4
    }

    private let up = SIMD3<Float>(0, 1, 0), right = SIMD3<Float>(1, 0, 0)

    @Test("Looking at the phone means looking straight ahead, wherever it is", arguments: [
        SIMD3<Float>(0, 0, 0.4), SIMD3(0.4, 0, 0), SIMD3(0, 0, -0.4), SIMD3(0.2, -0.3, 0.2), SIMD3(0, 0.3, 0.3),
    ])
    func looksAtPhone(camera: SIMD3<Float>) {
        let flat = (camera.x * camera.x + camera.z * camera.z).squareRoot()
        let facing = Rotation.combine(
            Rotation.around(up, by: atan2(camera.x, camera.z)),
            after: Rotation.around(right, by: -atan2(camera.y, flat))
        )
        // Check the test's own rotation first: the nose points at the phone.
        let nose = Rotation.apply(facing, to: SIMD3(0, 0, 1))
        #expect(((nose * camera).sum() / (camera * camera).sum().squareRoot()) > 0.999)
        #expect(isClose(FaceReading.head(facing, at: SIMD3(0, 0, 0), seenFrom: camera), Rotation.none))
    }

    @Test("Keeps a turn away from the phone, to the right side")
    func turnsAway() {
        let turn = Rotation.around(up, by: 0.5)
        // Facing the phone along x, then turned half a radian further.
        let rotation = Rotation.combine(turn, after: Rotation.around(up, by: .pi / 2))
        #expect(isClose(FaceReading.head(rotation, at: SIMD3(1, 1, 1), seenFrom: SIMD3(1.4, 1, 1)), turn))
    }

    @Test("Gives no rotation when the phone and the face are in one place")
    func noDistance() {
        #expect(FaceReading.head(Rotation.around(up, by: 1), at: SIMD3(1, 1, 1), seenFrom: SIMD3(1, 1, 1)) == Rotation.none)
    }

    @Test("Uses names the figure and the web app know")
    func names() {
        #expect(FaceScore.allCases.count == 51)
        let used = ["eyeBlinkLeft", "eyeBlinkRight", "jawOpen", "mouthSmileLeft", "mouthFrownRight", "mouthPucker",
                    "mouthFunnel", "eyeLookInLeft", "eyeLookOutRight", "eyeLookUpLeft", "eyeLookDownRight"]
        #expect(used.allSatisfy { FaceScore(rawValue: $0) != nil })
    }
}

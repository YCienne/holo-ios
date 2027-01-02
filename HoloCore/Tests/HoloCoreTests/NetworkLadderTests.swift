import HoloCore
import Testing

private func reading(_ voiceLoss: Double?, _ roundTrip: Double? = 100) -> NetworkReading {
    NetworkReading(roundTrip: roundTrip, voiceLoss: voiceLoss)
}

/// Carried over from the web app's networkLadder.test.ts.
@Suite("The weak network steps")
struct NetworkLadderTests {
    private let good = reading(0)
    private let weak = reading(0.06)
    private let veryWeak = reading(0.2)
    private let unknown = reading(nil, nil)
    private let down = NetworkLadder.readingsToStepDown
    private let up = NetworkLadder.readingsToStepUp

    private func level(from level: QualityLevel, _ runs: (NetworkReading, Int)...) -> QualityLevel {
        var ladder = NetworkLadder(level: level)
        for (reading, times) in runs {
            for _ in 0..<times { ladder.add(reading) }
        }
        return ladder.level
    }

    @Test("Stays normal on a good connection, including a relayed one at 400 ms")
    func staysNormal() {
        #expect(level(from: .normal, (good, 60)) == .normal)
        #expect(level(from: .normal, (reading(0, 400), 60)) == .normal)
    }

    @Test("Steps down only after three bad readings in a row", arguments: [
        (reading(0.05), QualityLevel.reduced), (reading(0, 600), .reduced),
        (reading(0.15), .frozen), (reading(0, 1200), .frozen),
    ])
    func stepsDown(bad: NetworkReading, expected: QualityLevel) {
        #expect(level(from: .normal, (bad, down - 1)) == .normal)
        #expect(level(from: .normal, (bad, down)) == expected)
        #expect(level(from: .normal, (bad, 2), (good, 1), (bad, 2), (good, 1), (bad, 2)) == .normal)
    }

    @Test("Counts readings from before reduced towards frozen")
    func countsOn() {
        #expect(level(from: .normal, (weak, 1), (veryWeak, 2)) == .reduced)
        #expect(level(from: .normal, (weak, 1), (veryWeak, 3)) == .frozen)
    }

    @Test("Recovers one step at a time, after ten good readings each")
    func recovers() {
        #expect(level(from: .frozen, (good, up - 1)) == .frozen)
        #expect(level(from: .frozen, (good, up)) == .reduced)
        #expect(level(from: .frozen, (good, up * 2 - 1)) == .reduced)
        #expect(level(from: .frozen, (good, up * 2)) == .normal)
        #expect(level(from: .reduced, (good, up - 1), (weak, 1), (good, up - 1)) == .reduced)
    }

    @Test("Stays between the limits for leaving and entering", arguments: [
        (QualityLevel.reduced, reading(0.04)), (.reduced, reading(0, 500)),
        (.frozen, reading(0.12)), (.frozen, reading(0, 1000)),
    ])
    func between(step: QualityLevel, between: NetworkReading) {
        #expect(level(from: step, (between, 60)) == step)
    }

    @Test("Stays where it is when nothing is known, and doesn't count across it", arguments: [
        QualityLevel.normal, .reduced, .frozen,
    ])
    func nothingKnown(step: QualityLevel) {
        #expect(level(from: step, (unknown, 60)) == step)
        #expect(level(from: .normal, (veryWeak, down - 1), (unknown, 1), (veryWeak, down - 1)) == .normal)
        #expect(level(from: .reduced, (good, up - 1), (unknown, 1), (good, 1)) == .reduced)
    }

    @Test("Judges by the one number it has")
    func oneNumber() {
        #expect(level(from: .normal, (reading(nil, 1300), down)) == .frozen)
        #expect(level(from: .reduced, (reading(nil, 100), up)) == .normal)
    }
}

@Suite("Sending less on a weak network")
struct ReducedMovementTests {
    private func send(_ quality: QualityLevel) throws -> [PoseFrame] {
        var sender = MovementSender()
        sender.quality = quality
        let face = FaceReading(head: Rotation.none, scores: ["jawOpen": 0.5])
        return try (0..<600).compactMap { index in
            try sender.message(at: Double(index) * 1000 / 60, joints: PoseFrame.resting.joints) { face }
                .map { try PoseFrame(parsing: $0) }
        }
    }

    @Test("Halves the movement and leaves out the knees and ankles when reduced")
    func reduced() throws {
        let frames = try send(.reduced)
        #expect((148...152).contains(frames.count))
        #expect(frames.allSatisfy { $0.joints[.leftKnee] == nil && $0.joints[.rightAnkle] == nil })
        #expect(frames.allSatisfy { $0.joints[.leftHip] != nil && !$0.face.isEmpty })
    }

    @Test("Sends no movement when frozen, and everything when normal")
    func others() throws {
        #expect(try send(.frozen).isEmpty)
        let normal = try send(.normal)
        #expect(normal.count >= 297)
        #expect(normal.allSatisfy { $0.joints[.leftKnee] != nil })
    }

    @Test("Carries on with the next number after a change")
    func numbers() throws {
        var sender = MovementSender()
        var sent: [Int] = []
        for (step, quality) in [QualityLevel.normal, .reduced, .frozen, .normal].enumerated() {
            sender.quality = quality
            for index in 0..<60 {
                let time = Double(step) * 1000 + Double(index) * 1000 / 60
                if let text = try sender.message(at: time, reading: { .notFound }) { sent.append(try PoseFrame(parsing: text).seq) }
            }
        }
        #expect(sent == Array(0..<sent.count))
    }
}

@Suite("Inviting someone")
struct InviteTests {
    @Test("Makes the web app's link for a room, and reads the code back from it")
    func link() throws {
        let room = try #require(RoomCode("ab3xqz"))
        #expect(room.inviteLink?.absoluteString == "https://holo-call.onrender.com/?room=AB3XQZ")
        #expect(RoomCode("https://holo-call.onrender.com/?room=AB3XQZ") == room)
        #expect(RoomCode(" https://holo-call.onrender.com/?room=ab3xqz ") == room)
        #expect(RoomCode("https://holo-call.onrender.com/") == nil)
        #expect(RoomCode("https://holo-call.onrender.com/?room=AB3") == nil)
    }
}

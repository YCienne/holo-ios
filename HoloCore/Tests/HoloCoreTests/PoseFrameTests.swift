import HoloCore
import Testing

@Suite("Pose messages")
struct PoseFrameTests {
    /// A valid message, with any part replaced by something else.
    private func message(
        type: String = #""pose""#,
        numbers: String = #""seq": 1, "t": 100"#,
        head: String = "[0, 0, 0, 1]",
        face: String = #"{ "jawOpen": 0.5 }"#,
        joints: String = #"{ "nose": { "x": 0.1, "y": 0.2, "z": 0.3, "visibility": 0.9 } }"#
    ) -> String {
        #"{ "type": \#(type), \#(numbers), "head": \#(head), "face": \#(face), "joints": \#(joints) }"#
    }

    @Test("Reads every part of a frame")
    func readsFrame() throws {
        #expect(try PoseFrame(parsing: message()) == PoseFrame(
            seq: 1,
            time: 100,
            head: SIMD4(0, 0, 0, 1),
            face: ["jawOpen": 0.5],
            joints: [.nose: Joint(position: SIMD3(0.1, 0.2, 0.3), visibility: 0.9)]
        ))
    }

    @Test("Reads the example in docs/protocol.md")
    func readsProtocolExample() throws {
        let frame = try PoseFrame(parsing: """
            {
              "type": "pose",
              "seq": 1042,
              "t": 34733.4,
              "head": [0.02, -0.11, 0.0, 0.994],
              "face": { "jawOpen": 0.41, "eyeBlinkLeft": 0.03, "eyeBlinkRight": 0.04 },
              "joints": {
                "leftShoulder": { "x": 0.17, "y": 0.45, "z": 0.08, "visibility": 0.99 },
                "rightShoulder": { "x": -0.17, "y": 0.45, "z": 0.07, "visibility": 0.99 },
                "leftElbow": { "x": 0.29, "y": 0.22, "z": 0.05, "visibility": 0.93 },
                "leftWrist": { "x": 0.33, "y": 0.02, "z": 0.14, "visibility": 0.31 }
              }
            }
            """)
        #expect(frame.seq == 1042)
        #expect(frame.time == 34733.4)
        #expect(frame.head == SIMD4(0.02, -0.11, 0, 0.994))
        #expect(frame.face == ["jawOpen": 0.41, "eyeBlinkLeft": 0.03, "eyeBlinkRight": 0.04])
        #expect(Set(frame.joints.keys) == [.leftShoulder, .rightShoulder, .leftElbow, .leftWrist])
        // Unsure joints are kept: hiding them is up to whoever draws them.
        #expect(frame.joints[.leftWrist] == Joint(position: SIMD3(0.33, 0.02, 0.14), visibility: 0.31))
    }

    @Test("Accepts a frame in which no face or body was found")
    func readsEmptyFrame() throws {
        let frame = try PoseFrame(parsing: message(face: "{}", joints: "{}"))
        #expect(frame.face.isEmpty)
        #expect(frame.joints.isEmpty)
    }

    @Test("Drops text that isn't JSON")
    func dropsNonJSON() {
        #expect(throws: MessageError.notJSON) { try PoseFrame(parsing: "not json") }
    }

    @Test("Drops a message over 16 KB, and reads one of exactly 16 KB")
    func dropsHugeMessages() throws {
        // Spaces after the JSON make it longer, and no less valid.
        let padding = PoseFrame.largestMessage - message().utf8.count
        let largest = message() + String(repeating: " ", count: padding)
        #expect(try PoseFrame(parsing: largest).seq == 1)
        #expect(throws: MessageError.tooLarge) { try PoseFrame(parsing: largest + " ") }
    }

    @Test("Drops a message of another type")
    func dropsOtherTypes() {
        #expect(throws: MessageError.unknownType("not-pose")) {
            try PoseFrame(parsing: message(type: #""not-pose""#))
        }
    }

    @Test("Drops a frame without a usable seq or t", arguments: [
        #""t": 100"#,
        #""seq": 1"#,
        #""seq": "1", "t": 100"#,
        #""seq": 1.5, "t": 100"#,
    ])
    func dropsBadNumbers(numbers: String) {
        #expect(throws: MessageError.malformed(type: "pose")) { try PoseFrame(parsing: message(numbers: numbers)) }
    }

    @Test("Drops a head that isn't four numbers", arguments: [
        "[0, 0, 0]", "[0, 0, 0, 1, 0]", "[]", #"[0, 0, 0, "1"]"#, "[0, 0, 0, null]",
    ])
    func dropsBadHead(head: String) {
        #expect(throws: MessageError.malformed(type: "pose")) { try PoseFrame(parsing: message(head: head)) }
    }

    @Test("Drops a face score that isn't a number, or is too big to be one", arguments: [
        #"{ "jawOpen": "wide" }"#, #"{ "jawOpen": 1e99 }"#,
    ])
    func dropsBadFace(face: String) {
        #expect(throws: (any Error).self) { try PoseFrame(parsing: message(face: face)) }
    }

    @Test("Drops a joint with a missing value, or a name we don't know", arguments: [
        #"{ "nose": { "x": 0.1, "y": 0.2 } }"#,
        #"{ "leftPinkyTip": { "x": 0.1, "y": 0.2, "z": 0.3, "visibility": 0.9 } }"#,
    ])
    func dropsBadJoint(joints: String) {
        #expect(throws: MessageError.malformed(type: "pose")) { try PoseFrame(parsing: message(joints: joints)) }
    }
}

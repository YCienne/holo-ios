import HoloCore
import Testing

@Suite("Server messages")
struct ServerMessageTests {
    // MARK: Carried over from the web app's parseServerMessage.test.ts

    @Test("Parses a message with only a type", arguments: [
        ("peer-joined", ServerMessage.peerJoined),
        ("peer-left", .peerLeft),
        ("room-full", .roomFull),
    ])
    func parsesBareMessage(type: String, expected: ServerMessage) throws {
        #expect(try ServerMessage(parsing: #"{"type":"\#(type)"}"#) == expected)
    }

    @Test("Parses an error")
    func parsesError() throws {
        let text = #"{"type":"error","code":"room-not-found","message":"No such room"}"#
        #expect(try ServerMessage(parsing: text) == .error(code: "room-not-found", message: "No such room"))
    }

    @Test("Parses an offer")
    func parsesOffer() throws {
        #expect(try ServerMessage(parsing: #"{"type":"offer","sdp":"v=0..."}"#) == .offer(sdp: "v=0..."))
    }

    @Test("Parses an answer")
    func parsesAnswer() throws {
        #expect(try ServerMessage(parsing: #"{"type":"answer","sdp":"v=0..."}"#) == .answer(sdp: "v=0..."))
    }

    @Test("Parses an ICE candidate")
    func parsesCandidate() throws {
        let text = #"{"type":"ice-candidate","candidate":{"candidate":"candidate:1 1 udp...","sdpMid":"0","sdpMLineIndex":0}}"#
        let expected = IceCandidate(candidate: "candidate:1 1 udp...", sdpMid: "0", sdpMLineIndex: 0)
        #expect(try ServerMessage(parsing: text) == .iceCandidate(expected))
    }

    @Test("Drops a bad message and says why", arguments: [
        ("not json", MessageError.notJSON),
        (#"{"foo":"bar"}"#, .missingType),
        (#"{"type":"not-a-real-type"}"#, .unknownType("not-a-real-type")),
        (#"{"type":"error","message":"oops"}"#, .malformed(type: "error")),
        (#"{"type":"offer"}"#, .malformed(type: "offer")),
        (#"{"type":"ice-candidate","candidate":"nope"}"#, .malformed(type: "ice-candidate")),
    ])
    func dropsBadMessage(text: String, reason: MessageError) {
        #expect(throws: reason) { try ServerMessage(parsing: text) }
    }

    // MARK: Added here

    @Test("Parses the protocol's ICE candidate example")
    func parsesProtocolExample() throws {
        let text = """
        {
          "type": "ice-candidate",
          "candidate": {
            "candidate": "candidate:842163049 1 udp 1677729535 203.0.113.7 46154 typ srflx raddr 0.0.0.0 rport 0",
            "sdpMid": "0",
            "sdpMLineIndex": 0,
            "usernameFragment": "EsAw"
          }
        }
        """
        let expected = IceCandidate(
            candidate: "candidate:842163049 1 udp 1677729535 203.0.113.7 46154 typ srflx raddr 0.0.0.0 rport 0",
            sdpMid: "0",
            sdpMLineIndex: 0,
            usernameFragment: "EsAw"
        )
        #expect(try ServerMessage(parsing: text) == .iceCandidate(expected))
    }

    @Test("Accepts an empty candidate with null fields, which marks the end of the list")
    func acceptsEndOfCandidates() throws {
        let text = #"{"type":"ice-candidate","candidate":{"candidate":"","sdpMid":null,"sdpMLineIndex":null,"usernameFragment":null}}"#
        #expect(try ServerMessage(parsing: text) == .iceCandidate(IceCandidate(candidate: "")))
    }

    @Test("Keeps line breaks in a session description")
    func keepsLineBreaks() throws {
        let text = #"{"type":"offer","sdp":"v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n"}"#
        #expect(try ServerMessage(parsing: text) == .offer(sdp: "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n"))
    }

    @Test("Ignores fields it doesn't know")
    func ignoresExtraFields() throws {
        #expect(try ServerMessage(parsing: #"{"type":"peer-joined","extra":1}"#) == .peerJoined)
    }

    @Test("Drops a candidate that is not usable", arguments: [
        "[]",
        "{}",
        #"{"candidate":1}"#,
        #"{"candidate":"a","sdpMid":0}"#,
        #"{"candidate":"a","sdpMLineIndex":"0"}"#,
        #"{"candidate":"a","sdpMLineIndex":-1}"#,
    ])
    func dropsUnusableCandidate(candidate: String) {
        #expect(throws: MessageError.malformed(type: "ice-candidate")) {
            try ServerMessage(parsing: #"{"type":"ice-candidate","candidate":\#(candidate)}"#)
        }
    }

    @Test("Drops JSON that isn't an object with a text type", arguments: ["null", "[]", "1", #"{"type":1}"#, #"{"type":null}"#])
    func dropsWrongShape(text: String) {
        #expect(throws: MessageError.missingType) { try ServerMessage(parsing: text) }
    }

    @Test("The reason never repeats a message's contents")
    func reasonHidesContents() throws {
        let text = #"{"type":"ice-candidate","candidate":{"candidate":"203.0.113.7","sdpMid":0}}"#
        let error = #expect(throws: MessageError.self) { try ServerMessage(parsing: text) }
        #expect(try #require(error).description == "malformed ice-candidate message")

        let longType = MessageError.unknownType(String(repeating: "a", count: 5000))
        #expect(longType.description.count < 100)
    }
}

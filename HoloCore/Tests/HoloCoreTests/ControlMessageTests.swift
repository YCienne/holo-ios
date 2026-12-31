import HoloCore
import Testing

@Suite("Control messages")
struct ControlMessageTests {
    // MARK: Carried over from the web app's parseControlMessage.test.ts

    @Test("Parses a hologram message")
    func parsesHologram() throws {
        #expect(try ControlMessage(parsing: #"{"type":"hologram","state":"off"}"#) == .hologram(.off))
    }

    @Test("Parses a quality message")
    func parsesQuality() throws {
        #expect(try ControlMessage(parsing: #"{"type":"quality","level":"reduced"}"#) == .quality(.reduced))
    }

    @Test("Parses a bye message")
    func parsesBye() throws {
        #expect(try ControlMessage(parsing: #"{"type":"bye"}"#) == .bye)
    }

    @Test("Drops a bad message and says why", arguments: [
        ("not json", MessageError.notJSON),
        (#"{"type":"nonsense"}"#, .unknownType("nonsense")),
        (#"{"type":"hologram","state":"sideways"}"#, .malformed(type: "hologram")),
        (#"{"type":"quality","level":"blazing"}"#, .malformed(type: "quality")),
    ])
    func dropsBadMessage(text: String, reason: MessageError) {
        #expect(throws: reason) { try ControlMessage(parsing: text) }
    }

    // MARK: Added here

    @Test("Writes the protocol's exact JSON, and reads it back", arguments: [
        (ControlMessage.hologram(.on), #"{"state":"on","type":"hologram"}"#),
        (.hologram(.off), #"{"state":"off","type":"hologram"}"#),
        (.quality(.normal), #"{"level":"normal","type":"quality"}"#),
        (.quality(.reduced), #"{"level":"reduced","type":"quality"}"#),
        (.quality(.frozen), #"{"level":"frozen","type":"quality"}"#),
        (.bye, #"{"type":"bye"}"#),
    ])
    func writesAndReadsBack(message: ControlMessage, text: String) throws {
        #expect(try message.encoded() == text)
        #expect(try ControlMessage(parsing: text) == message)
    }
}

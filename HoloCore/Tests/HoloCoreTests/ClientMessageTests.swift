import Foundation
import HoloCore
import Testing

@Suite("Client messages")
struct ClientMessageTests {
    @Test("Writes a join with the call's client ID")
    func writesJoin() throws {
        let id = try #require(UUID(uuidString: "5F0C8F3E-2B7A-4C55-9D5E-0C1F7F3F8A21"))
        #expect(try ClientMessage.join(clientID: id).encoded()
            == #"{"clientId":"5F0C8F3E-2B7A-4C55-9D5E-0C1F7F3F8A21","type":"join"}"#)
    }

    @Test("Writes an offer and an answer, keeping line breaks")
    func writesDescriptions() throws {
        #expect(try ClientMessage.offer(sdp: "v=0\r\n").encoded() == #"{"sdp":"v=0\r\n","type":"offer"}"#)
        #expect(try ClientMessage.answer(sdp: "v=0\r\n").encoded() == #"{"sdp":"v=0\r\n","type":"answer"}"#)
    }

    @Test("Writes an ICE candidate, leaving out fields it doesn't have")
    func writesCandidate() throws {
        let candidate = IceCandidate(candidate: "candidate:1", sdpMid: "0", sdpMLineIndex: 0)
        #expect(try ClientMessage.iceCandidate(candidate).encoded()
            == #"{"candidate":{"candidate":"candidate:1","sdpMLineIndex":0,"sdpMid":"0"},"type":"ice-candidate"}"#)
    }

    @Test("The other side can read what we send")
    func otherSideCanRead() throws {
        let candidate = IceCandidate(candidate: "candidate:1", sdpMid: "0", sdpMLineIndex: 0, usernameFragment: "EsAw")
        #expect(try ServerMessage(parsing: ClientMessage.offer(sdp: "v=0\r\n").encoded()) == .offer(sdp: "v=0\r\n"))
        #expect(try ServerMessage(parsing: ClientMessage.answer(sdp: "v=0\r\n").encoded()) == .answer(sdp: "v=0\r\n"))
        #expect(try ServerMessage(parsing: ClientMessage.iceCandidate(candidate).encoded()) == .iceCandidate(candidate))
    }
}

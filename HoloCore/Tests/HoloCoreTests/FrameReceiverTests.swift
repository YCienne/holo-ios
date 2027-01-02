import HoloCore
import Testing

@Suite("Dropping late frames")
struct FrameReceiverTests {
    private func message(_ seq: Int) -> String {
        #"{ "type": "pose", "seq": \#(seq), "t": \#(seq * 33), "head": [0, 0, 0, 1], "face": {}, "joints": {} }"#
    }

    @Test("Passes on frames that arrive in order")
    func inOrder() throws {
        var receiver = FrameReceiver()
        #expect(try receiver.receive(message(1))?.seq == 1)
        #expect(try receiver.receive(message(2))?.seq == 2)
    }

    @Test("Drops a frame that repeats or comes before the last one")
    func dropsLate() throws {
        var receiver = FrameReceiver()
        _ = try receiver.receive(message(5))
        #expect(try receiver.receive(message(5)) == nil)
        #expect(try receiver.receive(message(3)) == nil)
    }

    @Test("Carries on with newer frames after dropping a late one")
    func carriesOn() throws {
        var receiver = FrameReceiver()
        _ = try receiver.receive(message(5))
        _ = try receiver.receive(message(3))
        #expect(try receiver.receive(message(6))?.seq == 6)
    }

    @Test("A bad message doesn't change which frame was last")
    func survivesBadMessage() throws {
        var receiver = FrameReceiver()
        _ = try receiver.receive(message(5))
        #expect(throws: MessageError.notJSON) { try receiver.receive("not json") }
        #expect(try receiver.receive(message(5)) == nil)
        #expect(try receiver.receive(message(6))?.seq == 6)
    }
}

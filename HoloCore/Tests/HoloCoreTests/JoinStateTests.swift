import HoloCore
import Testing

@Suite("Joining a room")
struct JoinStateTests {
    private func state(after events: JoinEvent...) -> JoinState {
        var state = JoinState.idle
        for event in events { state.handle(event) }
        return state
    }

    private let notFound = JoinEvent.message(.error(code: "room-not-found", message: "No room with code AB3XQZ"))

    @Test("Waits for the other person once join is sent")
    func waits() {
        #expect(state(after: .started) == .connecting)
        #expect(state(after: .started, .joinSent) == .waitingForPeer)
    }

    @Test("Says the server is waking up only while nothing has answered")
    func wakes() {
        #expect(state(after: .started, .serverIsSlow) == .wakingServer)
        #expect(state(after: .started, .serverIsSlow, .joinSent) == .waitingForPeer)
        #expect(state(after: .started, .joinSent, .serverIsSlow) == .waitingForPeer)
    }

    @Test("Knows the other person is here from their offer or their arrival")
    func peerIsHere() {
        #expect(state(after: .started, .joinSent, .message(.offer(sdp: "v=0"))) == .peerHere)
        #expect(state(after: .started, .joinSent, .message(.peerJoined)) == .peerHere)
        #expect(state(after: .started, .message(.offer(sdp: "v=0")), .joinSent) == .peerHere)
    }

    @Test("Waits again when the other person leaves")
    func peerLeaves() {
        #expect(state(after: .started, .joinSent, .message(.peerJoined), .message(.peerLeft)) == .waitingForPeer)
    }

    @Test("Keeps the server's reason when the connection then closes")
    func keepsReason() {
        #expect(state(after: .started, .joinSent, notFound, .closed) == .failed(.roomNotFound))
        #expect(state(after: .started, notFound, .joinSent, .closed) == .failed(.roomNotFound))
        #expect(state(after: .started, .joinSent, .message(.roomFull), .closed) == .failed(.roomFull))
    }

    @Test("Treats an unknown error code as a refusal")
    func unknownError() {
        let error = ServerMessage.error(code: "something-new", message: "")
        #expect(state(after: .started, .joinSent, .message(error)) == .failed(.rejected))
    }

    @Test("Tells an unreachable server from a lost connection")
    func connectionProblems() {
        #expect(state(after: .started, .serverIsSlow, .closed) == .failed(.serverUnreachable))
        #expect(state(after: .started, .closed) == .failed(.serverUnreachable))
        #expect(state(after: .started, .joinSent, .closed) == .failed(.connectionLost))
    }

    @Test("Connects the call, and recovers from a short drop")
    func connectsCall() {
        let offer = JoinEvent.message(.offer(sdp: "v=0"))
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.connected)) == .inCall)
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.disconnected)) == .peerHere)
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.connected), .peerConnection(.disconnected)) == .interrupted)
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.connected), .peerConnection(.disconnected), .peerConnection(.connected)) == .inCall)
    }

    @Test("Tells a call that never connected from one that was lost")
    func callFails() {
        let offer = JoinEvent.message(.offer(sdp: "v=0"))
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.failed)) == .failed(.callNotConnected))
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.connected), .peerConnection(.failed)) == .interrupted)
        #expect(state(after: .started, .joinSent, offer, .peerConnection(.connected), .peerConnection(.failed), .gaveUp) == .failed(.callLost))
        #expect(state(after: .started, .joinSent, offer, .message(.peerLeft), .peerConnection(.failed)) == .waitingForPeer)
    }

    @Test("A call carries on without the server", arguments: [
        JoinEvent.closed,
        .message(.peerLeft),
        .message(.error(code: "invalid-message", message: "")),
    ])
    func callOutlivesServer(event: JoinEvent) {
        #expect(state(after: .started, .joinSent, .message(.peerJoined), .peerConnection(.connected), event) == .inCall)
    }

    @Test("Sets up the call again when the other person rejoins")
    func peerRejoins() {
        #expect(state(after: .started, .joinSent, .message(.peerJoined), .peerConnection(.connected), .message(.peerJoined)) == .interrupted)
        // A failed attempt doesn't end it: there may be time for another.
        #expect(state(after: .started, .joinSent, .message(.peerJoined), .peerConnection(.connected), .message(.peerJoined), .peerConnection(.failed)) == .interrupted)
    }

    @Test("Ends when the other person hangs up, whatever follows", arguments: [
        JoinEvent.peerConnection(.failed),
        .peerConnection(.disconnected),
        .message(.peerLeft),
        .closed,
    ])
    func peerHangsUp(event: JoinEvent) {
        let call: [JoinEvent] = [.started, .joinSent, .message(.peerJoined), .peerConnection(.connected), .peerHungUp]
        var state = JoinState.idle
        for event in call { state.handle(event) }
        #expect(state == .ended)
        #expect(!state.isActive)
        state.handle(event)
        #expect(state == .ended)
        state.handle(.started)
        #expect(state == .connecting)
    }

    @Test("Ignores late events after leaving, and can start again")
    func leaves() {
        #expect(state(after: .started, .joinSent, .left, .message(.peerJoined), .closed) == .idle)
        #expect(state(after: .started, notFound, .started) == .connecting)
    }
}

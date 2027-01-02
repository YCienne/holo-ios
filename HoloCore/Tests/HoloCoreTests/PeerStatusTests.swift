import HoloCore
import Testing

@Suite("Why the figure isn't moving")
struct PeerStatusTests {
    private func status(after messages: ControlMessage...) -> PeerStatus {
        var status = PeerStatus()
        for message in messages { status.handle(message) }
        return status
    }

    @Test("Says nothing while they move")
    func allWell() {
        #expect(status().notice(in: .inCall, isIdle: false) == nil)
        #expect(status(after: .quality(.reduced)).notice(in: .inCall, isIdle: false) == nil)
    }

    @Test("Follows their hologram, off and on")
    func hologram() {
        #expect(status(after: .hologram(.off)).notice(in: .inCall, isIdle: true) == .hologramPaused)
        #expect(status(after: .hologram(.off), .hologram(.on)).notice(in: .inCall, isIdle: false) == nil)
    }

    @Test("Explains a frozen figure, and one with no known reason")
    func frozen() {
        #expect(status(after: .quality(.frozen)).notice(in: .inCall, isIdle: true) == .weakConnection)
        #expect(status(after: .hologram(.off), .quality(.frozen)).notice(in: .inCall, isIdle: true) == .hologramPaused)
        #expect(status().notice(in: .inCall, isIdle: true) == .noMovement)
    }

    @Test("A lost connection comes first", arguments: [JoinState.interrupted, .peerHere])
    func reconnecting(state: JoinState) {
        #expect(status(after: .hologram(.off)).notice(in: state, isIdle: true) == .reconnecting)
    }

    @Test("Says nothing once the call is over")
    func over() {
        #expect(status().notice(in: .ended, isIdle: true) == nil)
    }
}

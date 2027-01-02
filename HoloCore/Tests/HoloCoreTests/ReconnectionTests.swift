import HoloCore
import Testing

/// Carried over from the web app's startCallSession.test.ts.
@Suite("Getting a dropped call back")
struct ReconnectionTests {
    private typealias R = Reconnection

    /// What happens from `start` up to and including `end`, by time.
    private func actions(_ reconnection: inout Reconnection, from start: Double, to end: Double) -> [Double: R.Action] {
        stride(from: start, through: end, by: 100).reduce(into: [:]) { actions, now in
            actions[now] = reconnection.due(at: now)
        }
    }

    @Test("Does nothing if the connection recovers by itself")
    func recovers() {
        var reconnection = R()
        reconnection.disconnected(at: 0)
        #expect(reconnection.isActive)
        #expect(actions(&reconnection, from: 0, to: R.selfRecovery - 100).isEmpty)
        reconnection.connected()
        #expect(!reconnection.isActive && reconnection.nextDue == nil)
        #expect(actions(&reconnection, from: 3000, to: 60_000).isEmpty)
    }

    @Test("Otherwise rejoins after three seconds, and at once when it has failed")
    func rejoins() {
        var dropped = R()
        dropped.disconnected(at: 0)
        #expect(dropped.nextDue == R.selfRecovery)
        #expect(dropped.due(at: R.selfRecovery) == .rejoin)
        var failed = R()
        failed.failed(at: 500)
        #expect(failed.due(at: 500) == .rejoin)
        #expect(failed.due(at: 600) == nil)
    }

    @Test("Keeps trying while there is no network, then gives up after 30 seconds")
    func givesUp() {
        var reconnection = R()
        reconnection.disconnected(at: 0)
        #expect(actions(&reconnection, from: 0, to: 3000) == [3000: .rejoin])
        reconnection.serverClosed(at: 3000) // Couldn't connect.
        // The next one just hangs.
        #expect(actions(&reconnection, from: 3000, to: 12_000) == [4000: .rejoin, 12_000: .rejoin])
        #expect(actions(&reconnection, from: 12_100, to: 90_000) == [20_000: .rejoin, 28_000: .rejoin, 30_000: .giveUp])
    }

    @Test("Gives an attempt its full time once the other side is back, but never more than 30 seconds")
    func fullTime() {
        var reconnection = R()
        reconnection.disconnected(at: 0)
        reconnection.peerReturned(at: 2900)
        #expect(actions(&reconnection, from: 2900, to: 10_800).isEmpty)
        #expect(reconnection.due(at: 10_900) == .rejoin)
        reconnection.peerReturned(at: 25_000)
        reconnection.failed(at: 29_500)
        #expect(actions(&reconnection, from: 29_500, to: 30_000) == [30_000: .giveUp])
    }

    @Test("Waits a moment after an attempt that fails at once")
    func noTightLoop() {
        var reconnection = R()
        reconnection.failed(at: 0)
        #expect(reconnection.due(at: 0) == .rejoin)
        reconnection.failed(at: 100)
        #expect(actions(&reconnection, from: 100, to: 1100) == [1100: .rejoin])
    }

    @Test("A call that is up carries on without the server")
    func serverOnly() {
        var reconnection = R()
        reconnection.serverClosed(at: 0)
        #expect(!reconnection.isActive)
        #expect(actions(&reconnection, from: 0, to: 60_000).isEmpty)
    }
}

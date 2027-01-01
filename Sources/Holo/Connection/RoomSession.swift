import Foundation
import HoloCore
import Observation

/// Joins a room and stays in it until we leave.
@MainActor
@Observable
final class RoomSession {
    private static let slowServerDelay = Duration.seconds(3)

    private(set) var state = JoinState.idle

    @ObservationIgnored private let server = SignallingServer()
    @ObservationIgnored private var client: SignallingClient?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    func join(_ room: RoomCode) {
        stop()
        state.handle(.started)
        tasks = [
            Task { await run(room) },
            Task {
                try? await Task.sleep(for: Self.slowServerDelay)
                handle(.serverIsSlow)
            },
        ]
    }

    func leave() {
        stop()
        state.handle(.left)
    }

    private func stop() {
        for task in tasks { task.cancel() }
        tasks = []
        client?.close()
        client = nil
    }

    private func run(_ room: RoomCode) async {
        do {
            try await server.wake()
            try Task.checkCancellation()

            let client = try SignallingClient(server: server, room: room)
            self.client = client
            defer { client.close() }

            // Listen while `join` is still being sent: for a wrong code the
            // server answers and closes at once, and we'd miss the reason.
            let joining = Task { await sendJoin(over: client) }
            defer { joining.cancel() }

            while state.isActive {
                let message = try await client.nextMessage()
                handle(.message(message))
            }
        } catch {
            handle(.closed)
        }
    }

    private func sendJoin(over client: SignallingClient) async {
        do {
            try await client.send(.join(clientID: UUID()))
            // Not if we left, or joined another room, in the meantime.
            if client === self.client { handle(.joinSent) }
        } catch {
            // The connection is broken, which `run` hears about as well.
        }
    }

    /// Ignores events from an attempt that has been replaced or left.
    private func handle(_ event: JoinEvent) {
        guard !Task.isCancelled else { return }
        state.handle(event)
    }
}

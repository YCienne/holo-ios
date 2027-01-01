import Foundation
import HoloCore
import Observation
import os

/// Joins a room and stays in it until we leave.
@MainActor
@Observable
final class RoomSession {
    private static let slowServerDelay = Duration.seconds(3)

    private(set) var state = JoinState.idle

    @ObservationIgnored private let server = SignallingServer()
    @ObservationIgnored private var client: SignallingClient?
    @ObservationIgnored private var attempt: Task<Void, Never>?
    @ObservationIgnored private var slowNotice: Task<Void, Never>?
    /// Who we are in the room we last tried. Trying the same room again keeps
    /// the ID, so the server gives us back our place instead of calling the
    /// room full while it still holds our dropped connection.
    @ObservationIgnored private var identity: (room: RoomCode, clientID: UUID)?

    func join(_ room: RoomCode) {
        stop()
        let clientID = identity.flatMap { $0.room == room ? $0.clientID : nil } ?? UUID()
        identity = (room, clientID)

        state.handle(.started)
        attempt = Task { await run(room, as: clientID) }
        slowNotice = Task {
            try? await Task.sleep(for: Self.slowServerDelay)
            handle(.serverIsSlow)
        }
    }

    func leave() {
        stop()
        identity = nil
        state.handle(.left)
    }

    private func stop() {
        attempt?.cancel()
        attempt = nil
        slowNotice?.cancel()
        slowNotice = nil
        client?.close()
        client = nil
    }

    private func run(_ room: RoomCode, as clientID: UUID) async {
        do {
            try await server.wake()
            try Task.checkCancellation()
            slowNotice?.cancel() // It's awake, so any wait from here isn't that.

            let client = try SignallingClient(server: server, room: room)
            self.client = client
            defer { client.close() }

            // Listen while `join` is still being sent: for a wrong code the
            // server answers and closes at once, and we'd miss the reason.
            let joining = Task { await sendJoin(as: clientID, over: client) }
            defer { joining.cancel() }

            while state.isActive {
                let message = try await client.nextMessage()
                handle(.message(message))
            }
        } catch {
            log(error, while: "connecting or listening")
            handle(.closed)
        }
    }

    private func sendJoin(as clientID: UUID, over client: SignallingClient) async {
        do {
            try await client.send(.join(clientID: clientID))
            // Not if we left, or joined another room, in the meantime.
            if client === self.client { handle(.joinSent) }
        } catch {
            // `run` hears about a broken connection as well, and reports it.
            log(error, while: "sending join")
        }
    }

    /// Logs only the kind of error: the full one includes the room's address.
    private func log(_ error: any Error, while action: String) {
        guard !Task.isCancelled else { return } // We ended it ourselves.
        let error = error as NSError
        Logger.signalling.error(
            "Failed while \(action, privacy: .public): \(error.domain, privacy: .public) \(error.code)"
        )
    }

    /// Ignores events from an attempt that has been replaced or left.
    private func handle(_ event: JoinEvent) {
        guard !Task.isCancelled else { return }
        state.handle(event)
    }
}

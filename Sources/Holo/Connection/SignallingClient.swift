import Foundation
import HoloCore
import os

extension Logger {
    static let signalling = Logger(subsystem: "io.github.ycienne.holo", category: "signalling")
}

/// One WebSocket connection to the signalling server.
@MainActor
final class SignallingClient {
    /// The server accepts 16 KiB messages, counted in characters, which can
    /// take up to 4 bytes each. Anything bigger is refused.
    private static let maximumMessageSize = 64 * 1024

    private let socket: URLSessionWebSocketTask

    init(server: SignallingServer, room: RoomCode) throws {
        socket = try server.webSocketTask(for: room)
        socket.maximumMessageSize = Self.maximumMessageSize
        socket.resume()
    }

    /// Returns once the connection is open and the message has gone out.
    func send(_ message: ClientMessage) async throws {
        try await socket.send(.string(message.encoded()))
    }

    /// Waits for the next valid message. Drops and logs the others.
    func nextMessage() async throws -> ServerMessage {
        while true {
            guard case .string(let text) = try await socket.receive() else {
                Logger.signalling.warning("Dropped a server message: not text")
                continue
            }
            do {
                return try ServerMessage(parsing: text)
            } catch {
                // Safe to show in full: the reason never holds an address.
                Logger.signalling.warning("Dropped a server message: \(error.description, privacy: .public)")
            }
        }
    }

    func close() {
        socket.cancel(with: .normalClosure, reason: nil)
    }
}

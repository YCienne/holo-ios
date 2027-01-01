import Foundation
import HoloCore
import os

/// The existing Holo server: where it is, and how to wake it.
struct SignallingServer {
    private static let host = "holo-signalling.onrender.com"
    /// Waking takes about a minute, so allow some more than that.
    private static let wakeLimit = Duration.seconds(90)
    private static let requestLimit = Duration.seconds(30)
    private static let retryDelay = Duration.seconds(1)

    private struct Health: Decodable {
        let status: String
    }

    // Keeps no cookies or cache on the phone.
    let urlSession = URLSession(configuration: .ephemeral)

    /// Returns once the server answers. Throws if it doesn't in time, or if
    /// the phone is offline.
    func wake() async throws {
        let url = try Self.url(scheme: "https", path: "/health")
        let deadline = ContinuousClock.now + Self.wakeLimit

        while true {
            // The last request mustn't run past the deadline, but a timeout of
            // zero or less wouldn't be a limit at all.
            let limit = max(.seconds(1), min(Self.requestLimit, deadline - ContinuousClock.now))
            do {
                let request = URLRequest(url: url, timeoutInterval: limit / .seconds(1))
                let (data, _) = try await urlSession.data(for: request)
                // Render can answer with a page of its own while the server
                // starts, so check that it really is ours.
                if try JSONDecoder().decode(Health.self, from: data).status == "ok" { return }
            } catch let error as URLError where error.code == .notConnectedToInternet {
                throw error // Waiting for the server won't help.
            } catch {
                try Task.checkCancellation()
            }
            guard ContinuousClock.now + Self.retryDelay < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: Self.retryDelay)
        }
    }

    /// The servers that help the two devices reach each other.
    func iceServers() async throws -> [IceServer] {
        let url = try Self.url(scheme: "https", path: "/ice-config")
        do {
            let (data, _) = try await urlSession.data(for: URLRequest(url: url, timeoutInterval: 10))
            return try IceServer.list(from: data)
        } catch {
            try Task.checkCancellation()
            // Most calls connect without our relay, so carry on. Don't log the
            // error itself, because the response holds a login.
            Logger.signalling.warning("Couldn't read the ICE settings: using the public STUN server")
            return IceServer.fallback
        }
    }

    func webSocketTask(for room: RoomCode) throws -> URLSessionWebSocketTask {
        urlSession.webSocketTask(with: try Self.url(scheme: "wss", path: "/ws/\(room.text)"))
    }

    private static func url(scheme: String, path: String) throws -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = path
        guard let url = components.url else { throw URLError(.badURL) }
        return url
    }
}

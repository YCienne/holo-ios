import Foundation

/// A server that helps two devices find a way to reach each other.
///
/// The login is private: never log one of these.
public struct IceServer: Equatable, Sendable {
    public let urls: [String]
    public let username: String?
    public let credential: String?

    public init(urls: [String], username: String? = nil, credential: String? = nil) {
        self.urls = urls
        self.username = username
        self.credential = credential
    }

    /// Used when the server's own settings can't be read. It's the same one
    /// the web app uses.
    public static let fallback = [IceServer(urls: ["stun:stun.l.google.com:19302"])]

    private struct Response: Decodable {
        let iceServers: [IceServer]
    }

    private struct NoServers: Error {}

    /// Checks the server's `/ice-config` response. Throws if it holds no
    /// server we can use, so that the caller falls back.
    public static func list(from data: Data) throws -> [IceServer] {
        // Skip a server without addresses instead of refusing them all, which
        // would lose a relay listed next to it.
        let servers = try JSONDecoder().decode(Response.self, from: data).iceServers
            .filter { !$0.urls.isEmpty }
        guard !servers.isEmpty else { throw NoServers() }
        return servers
    }
}

extension IceServer: Decodable {
    private enum CodingKeys: String, CodingKey {
        case urls, username, credential
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A browser accepts one address as well as a list.
        if let url = try? container.decode(String.self, forKey: .urls) {
            urls = [url]
        } else {
            urls = try container.decode([String].self, forKey: .urls)
        }
        username = try container.decodeIfPresent(String.self, forKey: .username)
        credential = try container.decodeIfPresent(String.self, forKey: .credential)

        // WebRTC refuses a relay without a login, which would stop the whole
        // call from starting.
        let isRelay = urls.contains { url in
            let url = url.lowercased()
            return url.hasPrefix("turn:") || url.hasPrefix("turns:")
        }
        if isRelay, (username ?? "").isEmpty || (credential ?? "").isEmpty {
            throw DecodingError.dataCorruptedError(
                forKey: .credential, in: container, debugDescription: "A relay needs a login"
            )
        }
    }
}

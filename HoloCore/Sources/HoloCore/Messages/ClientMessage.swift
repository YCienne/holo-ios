import Foundation

/// A message we send to the signalling server.
public enum ClientMessage: Equatable, Sendable {
    /// `clientID` is random, made for one call and never stored. Sending the
    /// same one again after a network drop takes our old place in the room.
    case join(clientID: UUID)
    case offer(sdp: String)
    case answer(sdp: String)
    case iceCandidate(IceCandidate)

    /// The message as JSON, ready to send.
    public func encoded() throws -> String {
        try messageText()
    }
}

extension ClientMessage: Encodable {
    private enum CodingKeys: String, CodingKey {
        case type, clientId, sdp, candidate
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .join(let clientID):
            try container.encode("join", forKey: .type)
            try container.encode(clientID, forKey: .clientId)
        case .offer(let sdp):
            try container.encode("offer", forKey: .type)
            try container.encode(sdp, forKey: .sdp)
        case .answer(let sdp):
            try container.encode("answer", forKey: .type)
            try container.encode(sdp, forKey: .sdp)
        case .iceCandidate(let candidate):
            try container.encode("ice-candidate", forKey: .type)
            try container.encode(candidate, forKey: .candidate)
        }
    }
}

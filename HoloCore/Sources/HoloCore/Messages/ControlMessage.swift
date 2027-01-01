/// Whether the sender's hologram is being tracked and sent.
public enum HologramState: String, Codable, Sendable {
    case on
    case off
}

/// How much movement the sender is sending now. It reports, and doesn't ask
/// the other side to change anything.
public enum QualityLevel: String, Codable, Sendable {
    case normal
    case reduced
    case frozen
}

/// A message on the `control` channel, in either direction.
public enum ControlMessage: Equatable, Sendable {
    case hologram(HologramState)
    case quality(QualityLevel)
    /// The sender is hanging up on purpose, so don't try to reconnect.
    case bye

    private struct HologramFields: Decodable {
        let state: HologramState
    }

    private struct QualityFields: Decodable {
        let level: QualityLevel
    }

    /// Checks a raw `control` message. Throws the reason if it has to be dropped.
    public init(parsing text: String) throws(MessageError) {
        let incoming = try IncomingMessage(text)
        switch incoming.type {
        case "hologram":
            self = .hologram(try incoming.fields(HologramFields.self).state)
        case "quality":
            self = .quality(try incoming.fields(QualityFields.self).level)
        case "bye":
            self = .bye
        default:
            throw .unknownType(incoming.type)
        }
    }

    /// The message as JSON, ready to send.
    public func encoded() throws -> String {
        try messageText()
    }
}

extension ControlMessage: Encodable {
    private enum CodingKeys: String, CodingKey {
        case type, state, level
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hologram(let state):
            try container.encode("hologram", forKey: .type)
            try container.encode(state, forKey: .state)
        case .quality(let level):
            try container.encode("quality", forKey: .type)
            try container.encode(level, forKey: .level)
        case .bye:
            try container.encode("bye", forKey: .type)
        }
    }
}

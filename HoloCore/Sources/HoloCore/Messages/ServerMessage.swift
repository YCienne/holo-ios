/// A message the signalling server sends us.
public enum ServerMessage: Equatable, Sendable {
    case peerJoined
    case peerLeft
    case roomFull
    /// `code` stays as text because the server may add new ones.
    case error(code: String, message: String)
    case offer(sdp: String)
    case answer(sdp: String)
    case iceCandidate(IceCandidate)

    private struct ErrorFields: Decodable {
        let code: String
        let message: String
    }

    private struct DescriptionFields: Decodable {
        let sdp: String
    }

    private struct CandidateFields: Decodable {
        let candidate: IceCandidate
    }

    /// Checks a raw WebSocket message. Throws the reason if it has to be dropped.
    public init(parsing text: String) throws(MessageError) {
        let incoming = try IncomingMessage(text)
        switch incoming.type {
        case "peer-joined":
            self = .peerJoined
        case "peer-left":
            self = .peerLeft
        case "room-full":
            self = .roomFull
        case "error":
            let fields = try incoming.fields(ErrorFields.self)
            self = .error(code: fields.code, message: fields.message)
        case "offer":
            self = .offer(sdp: try incoming.fields(DescriptionFields.self).sdp)
        case "answer":
            self = .answer(sdp: try incoming.fields(DescriptionFields.self).sdp)
        case "ice-candidate":
            self = .iceCandidate(try incoming.fields(CandidateFields.self).candidate)
        default:
            throw .unknownType(incoming.type)
        }
    }
}

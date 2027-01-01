/// Where we are in joining a room.
public enum JoinState: Equatable, Sendable {
    case idle
    case connecting
    /// Render puts the server to sleep when nobody uses it.
    case wakingServer
    case waitingForPeer
    case peerHere
    case failed(JoinFailure)
}

public enum JoinFailure: Equatable, Sendable {
    case roomNotFound
    case roomFull
    case serverUnreachable
    case connectionLost
    /// The server sent an error this app doesn't know.
    case rejected
}

public enum JoinEvent: Equatable, Sendable {
    case started
    case serverIsSlow
    /// Our `join` was sent. The server only answers it if something is wrong.
    case joinSent
    case message(ServerMessage)
    /// The connection ended, or never opened.
    case closed
    case left
}

extension JoinState {
    public mutating func handle(_ event: JoinEvent) {
        switch event {
        case .started:
            self = .connecting
            return
        case .left:
            self = .idle
            return
        default:
            break
        }

        // Late events must not bring back an attempt that is over. The server
        // closes the connection right after an error, for example, and that
        // must not replace the reason.
        guard isActive else { return }

        switch event {
        case .started, .left:
            break
        case .serverIsSlow:
            if self == .connecting { self = .wakingServer }
        case .joinSent:
            // The other person's offer can arrive before we hear that our
            // `join` was sent.
            if !isInRoom { self = .waitingForPeer }
        case .message(let message):
            handle(message)
        case .closed:
            self = .failed(isInRoom ? .connectionLost : .serverUnreachable)
        }
    }

    /// Whether an attempt is running or we are in the room.
    public var isActive: Bool {
        switch self {
        case .connecting, .wakingServer, .waitingForPeer, .peerHere: true
        case .idle, .failed: false
        }
    }

    private var isInRoom: Bool {
        self == .waitingForPeer || self == .peerHere
    }

    private mutating func handle(_ message: ServerMessage) {
        switch message {
        case .peerJoined, .offer:
            self = .peerHere
        case .peerLeft:
            self = .waitingForPeer
        case .roomFull:
            self = .failed(.roomFull)
        case .error(let code, _):
            self = .failed(code == "room-not-found" ? .roomNotFound : .rejected)
        case .answer, .iceCandidate:
            break
        }
    }
}

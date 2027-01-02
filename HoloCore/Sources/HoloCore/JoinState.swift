/// Where we are in joining a room, and in the call that follows.
public enum JoinState: Equatable, Sendable {
    case idle
    case connecting
    /// Render puts the server to sleep when nobody uses it.
    case wakingServer
    case waitingForPeer
    /// The other person is in the room, and the call is being set up.
    case peerHere
    case inCall
    /// The call dropped, and we are trying to get it back.
    case interrupted
    /// The other person hung up.
    case ended
    case failed(JoinFailure)
}

public enum JoinFailure: Equatable, Sendable {
    case roomNotFound
    case roomFull
    case serverUnreachable
    case connectionLost
    /// The two devices found no way to reach each other.
    case callNotConnected
    case callLost
    /// The server limits how many rooms one address can make in a minute.
    case tooManyRooms
    /// The server sent an error this app doesn't know.
    case rejected
}

/// How the direct connection to the other person is doing.
public enum PeerConnectionState: Equatable, Sendable {
    case connected
    case disconnected
    case failed
}

public enum JoinEvent: Equatable, Sendable {
    case started
    case serverIsSlow
    /// Our `join` was sent. The server only answers it if something is wrong.
    case joinSent
    case message(ServerMessage)
    /// The connection ended, or never opened.
    case closed
    case peerConnection(PeerConnectionState)
    /// The call dropped and didn't come back in time.
    case gaveUp
    case tooManyRooms
    /// They sent `bye`, so the call is over and isn't coming back.
    case peerHungUp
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
        case .peerConnection(let connection):
            handle(connection)
        case .gaveUp:
            self = .failed(.callLost)
        case .tooManyRooms:
            self = .failed(.tooManyRooms)
        case .peerHungUp:
            self = .ended
        case .closed:
            // Voice and movement don't go through the server, so a call
            // carries on without it.
            guard !isCallUp else { return }
            self = .failed(isInRoom ? .connectionLost : .serverUnreachable)
        }
    }

    /// Whether an attempt is running or we are in the room.
    public var isActive: Bool {
        switch self {
        case .connecting, .wakingServer, .waitingForPeer, .peerHere, .inCall, .interrupted: true
        case .idle, .ended, .failed: false
        }
    }

    private var isInRoom: Bool {
        self == .waitingForPeer || self == .peerHere || isCallUp
    }

    private var isCallUp: Bool {
        self == .inCall || self == .interrupted
    }

    private mutating func handle(_ connection: PeerConnectionState) {
        switch connection {
        case .connected:
            self = .inCall
        case .disconnected:
            if self == .inCall { self = .interrupted }
        case .failed:
            if isCallUp {
                self = .interrupted // `Reconnection` decides when it's over.
            } else if self == .peerHere {
                self = .failed(.callNotConnected)
            }
        }
    }

    private mutating func handle(_ message: ServerMessage) {
        switch message {
        case .peerJoined, .offer:
            // During a call this means that one of us rejoined, and a new
            // connection replaces the old one.
            self = isCallUp ? .interrupted : .peerHere
        case .peerLeft, .roomFull, .error:
            // Only about the server, so a call that is up carries on.
            guard !isCallUp else { return }
            handleServerNews(message)
        case .answer, .iceCandidate:
            break
        }
    }

    private mutating func handleServerNews(_ message: ServerMessage) {
        switch message {
        case .peerLeft:
            self = .waitingForPeer
        case .roomFull:
            self = .failed(.roomFull)
        case .error(let code, _):
            self = .failed(code == "room-not-found" ? .roomNotFound : .rejected)
        case .peerJoined, .offer, .answer, .iceCandidate:
            break
        }
    }
}

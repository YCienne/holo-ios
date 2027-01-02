import Foundation
import HoloCore
import Observation
import os

/// Joins a room, sets up the call, and stays until we leave.
@MainActor
@Observable
final class RoomSession {
    private static let slowServerDelay = Duration.seconds(3)
    /// Closing straight after `bye` could drop it before it's on its way.
    private static let goodbyeDelay = Duration.milliseconds(250)
    /// WebRTC can't be told that the other side has no more candidates, and
    /// without that it can wait for one forever.
    private static let connectLimit = Duration.seconds(30)

    private(set) var state = JoinState.idle
    /// The room we are in or joining, to invite the other person to.
    private(set) var room: RoomCode?
    /// Whether the call has connected, and isn't over yet. It stays true while
    /// a dropped call comes back, so the figure keeps its place.
    private(set) var isInCall = false
    /// What the other person's app says about itself.
    private(set) var peer = PeerStatus()
    private(set) var microphone = Microphone.on
    /// Whether we send our own movement.
    private(set) var hologram = HologramState.on
    /// How much movement we send, for how well the network copes.
    private(set) var quality = QualityLevel.normal
    /// How many movement frames arrive each second.
    private(set) var movementRate = 0

    @ObservationIgnored private let server = SignallingServer()
    @ObservationIgnored private var client: SignallingClient?
    @ObservationIgnored private var iceServers: [IceServer] = []
    @ObservationIgnored private var peerConnection: PeerConnection?
    @ObservationIgnored private var movementSender = MovementSender()
    @ObservationIgnored private var attempt: Task<Void, Never>?
    /// Handles the server's messages on `client`.
    @ObservationIgnored private var serving: Task<Void, Never>?
    @ObservationIgnored private var reconnection = Reconnection()
    @ObservationIgnored private var reconnectTimer: Task<Void, Never>?
    @ObservationIgnored private var connectTimer: Task<Void, Never>?
    @ObservationIgnored private var slowNotice: Task<Void, Never>?
    @ObservationIgnored private var peerEvents: Task<Void, Never>?
    @ObservationIgnored private var rateUpdates: Task<Void, Never>?
    /// The connection we said goodbye on, until it closes.
    @ObservationIgnored private var leavingConnection: PeerConnection?
    /// Who we are in the room we last tried. Trying the same room again keeps
    /// the ID, so the server gives us back our place instead of calling the
    /// room full while it still holds our dropped connection.
    @ObservationIgnored private var identity: (room: RoomCode, clientID: UUID)?

    func join(_ room: RoomCode) {
        start { _ in room }
    }

    /// Makes a new room and waits there for the other person.
    func startCall() {
        start { try await $0.createRoom() }
    }

    private func start(in findRoom: @escaping @MainActor (SignallingServer) async throws -> RoomCode) {
        stop()
        room = nil
        state.handle(.started)
        attempt = Task { await run(findRoom) }
    }

    private func noticeSlowServer() {
        slowNotice = Task {
            try? await Task.sleep(for: Self.slowServerDelay)
            handle(.serverIsSlow)
        }
    }

    func leave() {
        var goodbye: PeerConnection?
        if let peerConnection, peerConnection.send(.bye) {
            goodbye = peerConnection
            self.peerConnection = nil // So `stop` doesn't close it yet.
        }
        stop()
        if let goodbye { closeSoon(goodbye) }
        identity = nil
        room = nil
        state.handle(.left)
        isInCall = false
    }

    private func stop() {
        attempt?.cancel()
        attempt = nil
        slowNotice?.cancel()
        slowNotice = nil
        reconnectTimer?.cancel()
        reconnectTimer = nil
        reconnection.connected()
        closeClient()
        closeLeavingConnection()
        closePeerConnection()
    }

    private func closeClient() {
        serving?.cancel()
        serving = nil
        client?.close()
        client = nil
    }

    private func closeSoon(_ connection: PeerConnection) {
        leavingConnection = connection
        Task {
            try? await Task.sleep(for: Self.goodbyeDelay)
            // Joining again may have closed it already.
            guard leavingConnection === connection else { return }
            closeLeavingConnection()
        }
    }

    private func closeLeavingConnection() {
        leavingConnection?.close()
        leavingConnection = nil
    }

    private func closePeerConnection() {
        peerEvents?.cancel()
        peerEvents = nil
        rateUpdates?.cancel()
        rateUpdates = nil
        connectTimer?.cancel()
        connectTimer = nil
        movementRate = 0
        peer = PeerStatus()
        peerConnection?.close()
        peerConnection = nil
    }

    /// The other person's pose to draw at `now`, in milliseconds.
    func movement(at now: Double) -> PoseFrame? {
        peerConnection?.movement.frame(at: now)
    }

    /// Milliseconds from one phone to the other: half the time there and back.
    func networkDelay() async -> Double? {
        await peerConnection?.networkReading().roundTrip.map { $0 / 2 }
    }

    /// How long playback waits to keep movement even, in milliseconds.
    var playbackWait: Double? { peerConnection?.movement.playbackWait }

    /// Stop tracking before turning it off, and start after turning it on. Then
    /// `hologram: off` is only sent once nothing more can follow it.
    func setHologram(_ state: HologramState) {
        guard state != hologram else { return }
        hologram = state
        movementSender.hologram = state
        peerConnection?.send(.hologram(state))
    }

    /// Sends our movement, unless the hologram is off or it's too soon.
    /// `time` is when the camera saw it, in milliseconds.
    func sendMovement(at time: Double, joints: [JointName: Joint] = [:], reading readFace: () -> FaceReading) {
        guard state == .inCall, let peerConnection else { return }
        do {
            guard let message = try movementSender.message(at: time, joints: joints, reading: readFace) else { return }
            peerConnection.sendMovement(message)
        } catch {
            log(error, while: "encoding movement")
        }
    }

    /// How loud our voice is, from 0 to 1. Nothing while muted, or the mouth
    /// would show that we speak.
    func voiceLoudness() async -> Float {
        guard microphone == .on else { return 0 }
        return await peerConnection?.voiceLoudness() ?? 0
    }

    func setMuted(_ isMuted: Bool) {
        guard microphone != .refused else { return }
        microphone = isMuted ? .muted : .on
        peerConnection?.isMuted = isMuted
    }

    private func run(_ findRoom: @MainActor (SignallingServer) async throws -> RoomCode) async {
        do {
            // First, because the call is set up differently without it.
            let isAllowed = await Microphone.isAllowed()
            try Task.checkCancellation()
            microphone = isAllowed ? .on : .refused

            noticeSlowServer() // Only now: the question above can take a while.
            try await server.wake()
            try Task.checkCancellation()
            slowNotice?.cancel() // It's awake, so any wait from here isn't that.

            let room = try await findRoom(server)
            try Task.checkCancellation()
            self.room = room
            let clientID = identity.flatMap { $0.room == room ? $0.clientID : nil } ?? UUID()
            identity = (room, clientID)

            // Before joining, because an offer can arrive straight after.
            iceServers = try await server.iceServers()
            try Task.checkCancellation()

            try enter(room, as: clientID)
        } catch SignallingServer.Failure.tooManyRequests {
            handle(.tooManyRooms)
        } catch {
            log(error, while: "connecting")
            handle(.closed)
        }
    }

    /// Enters the room, at first or again. The server gives us back our place
    /// for the same ID.
    private func enter(_ room: RoomCode, as clientID: UUID) throws {
        closeClient()
        let client = try SignallingClient(server: server, room: room)
        self.client = client
        serving = Task { await serve(client, as: clientID) }
    }

    private func serve(_ client: SignallingClient, as clientID: UUID) async {
        defer { client.close() }
        do {
            // Listen while `join` is still being sent: for a wrong code the
            // server answers and closes at once, and we'd miss the reason.
            let joining = Task { await sendJoin(as: clientID, over: client) }
            defer { joining.cancel() }

            while state.isActive {
                let message = try await client.nextMessage()
                try Task.checkCancellation()
                handle(.message(message))
                // The server restarted and forgot the room, so trying again is
                // no use.
                if reconnection.isActive, case .error("room-not-found", _) = message { giveUp() }
                // One message at a time: a candidate must not overtake the
                // offer it belongs to.
                await respond(to: message, over: client)
            }
        } catch {
            log(error, while: "listening")
            guard !Task.isCancelled, client === self.client else { return }
            self.client = nil
            handle(.closed)
            reconnection.serverClosed(at: MovementFeed.now)
            waitForReconnection()
        }
    }

    // MARK: Getting a dropped call back

    /// Keeps a timer for the next thing to do, if there is one.
    private func waitForReconnection() {
        reconnectTimer?.cancel()
        reconnectTimer = nil
        guard let due = reconnection.nextDue else { return }
        reconnectTimer = Task {
            try? await Task.sleep(for: .milliseconds(max(0, due - MovementFeed.now)))
            guard !Task.isCancelled else { return }
            reconnectTimer = nil // So that what follows doesn't cancel itself.
            switch reconnection.due(at: MovementFeed.now) {
            case .rejoin: rejoin()
            case .giveUp: giveUp()
            case nil: break
            }
            waitForReconnection()
        }
    }

    private func rejoin() {
        guard let identity else { return }
        do {
            try enter(identity.room, as: identity.clientID)
        } catch {
            log(error, while: "rejoining")
        }
    }

    private func giveUp() {
        reconnection.connected()
        handle(.gaveUp)
    }

    private func connectionChanged(to state: PeerConnectionState) {
        guard !Task.isCancelled else { return }
        let wasInCall = isInCall
        handle(.peerConnection(state))
        switch state {
        case .connected:
            connectTimer?.cancel()
            reconnection.connected()
        // Before the first connection there's no call to get back.
        case .disconnected where wasInCall: reconnection.disconnected(at: MovementFeed.now)
        case .failed where wasInCall: reconnection.failed(at: MovementFeed.now)
        case .disconnected, .failed: return
        }
        waitForReconnection()
    }

    /// Call before answering someone who is setting up a new connection.
    private func prepareForPeer() async throws {
        guard isInCall else { return }
        reconnection.peerReturned(at: MovementFeed.now)
        waitForReconnection()
        // The relay's login can run out during a long call.
        if let servers = await server.refreshedIceServers() { iceServers = servers }
        try Task.checkCancellation()
    }

    private func limitConnecting(_ connection: PeerConnection) {
        connectTimer = Task {
            try? await Task.sleep(for: Self.connectLimit)
            guard !Task.isCancelled, connection === peerConnection, state == .peerHere else { return }
            connectTimer = nil
            connectionChanged(to: .failed)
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

    // MARK: Setting up the call

    private func respond(to message: ServerMessage, over client: SignallingClient) async {
        do {
            switch message {
            case .offer(let sdp):
                try await prepareForPeer()
                let connection = try replacePeerConnection()
                let answer = try await connection.createAnswer(to: sdp)
                try Task.checkCancellation()
                try await client.send(.answer(sdp: answer))
                try Task.checkCancellation()
                listen(to: connection, over: client)
            case .peerJoined:
                // Whoever was in the room first makes the offer.
                try await prepareForPeer()
                let connection = try replacePeerConnection()
                let offer = try await connection.createOffer()
                try Task.checkCancellation()
                try await client.send(.offer(sdp: offer))
                try Task.checkCancellation()
                listen(to: connection, over: client)
            case .answer(let sdp):
                try await peerConnection?.accept(answer: sdp)
            case .iceCandidate(let candidate):
                try await peerConnection?.add(candidate)
            case .peerLeft:
                // A half-made connection is no use to whoever comes next.
                if state == .waitingForPeer { closePeerConnection() }
            case .roomFull, .error:
                break
            }
        } catch {
            log(error, while: "setting up the call")
            switch message {
            case .offer, .peerJoined: connectionChanged(to: .failed)
            case .answer where !isInCall: connectionChanged(to: .failed)
            // While reconnecting, an answer can be for a connection that has just
            // been replaced. And a call can connect without one candidate.
            default: break
            }
        }
    }

    /// A connection that has been through an offer can't be used for another.
    private func replacePeerConnection() throws -> PeerConnection {
        closePeerConnection()
        let connection = try PeerConnection(iceServers: iceServers, sendsVoice: microphone != .refused)
        connection.isMuted = microphone == .muted // Also after they rejoin.
        peerConnection = connection
        setQuality(.normal) // What we know is about the old connection.
        limitConnecting(connection)
        return connection
    }

    /// Call once our offer or answer has been sent. Until then our candidates
    /// wait in the stream, because the other side couldn't use them yet.
    private func listen(to connection: PeerConnection, over client: SignallingClient) {
        measureMovement(on: connection)
        peerEvents = Task {
            for await event in connection.events {
                guard !Task.isCancelled else { return }
                switch event {
                case .state(let state):
                    connectionChanged(to: state)
                case .controlOpened:
                    // They assume it's on until told otherwise.
                    connection.send(.hologram(hologram))
                    if quality != .normal { connection.send(.quality(quality)) }
                case .control(let message):
                    peer.handle(message)
                    if message == .bye { handle(.peerHungUp) }
                case .candidate(let candidate):
                    do {
                        try await client.send(.iceCandidate(candidate))
                    } catch {
                        log(error, while: "sending a candidate")
                    }
                }
            }
        }
    }

    private func measureMovement(on connection: PeerConnection) {
        rateUpdates = Task {
            var ladder = NetworkLadder()
            let clock = ContinuousClock()
            var start = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let now = clock.now
                movementRate = connection.movement.rate(over: now - start)
                start = now

                let reading = await connection.networkReading()
                guard !Task.isCancelled else { return }
                guard state == .inCall else { continue } // It says nothing then.
                ladder.add(reading)
                setQuality(ladder.level)
            }
        }
    }

    /// Changes what we send first, and then says so.
    private func setQuality(_ level: QualityLevel) {
        guard level != quality else { return }
        quality = level
        movementSender.quality = level
        if state == .inCall { peerConnection?.send(.quality(level)) }
    }

    // MARK: Events

    /// Ignores events from an attempt that has been replaced or left.
    private func handle(_ event: JoinEvent) {
        guard !Task.isCancelled else { return }
        state.handle(event)
        if state == .inCall { isInCall = true }
        if !state.isActive { isInCall = false }
        // Nothing may keep running, or playing, once the attempt has failed.
        if !state.isActive { stop() }
    }

    /// Logs only the kind of error: the full one can include the room's
    /// address or the other person's.
    private func log(_ error: any Error, while action: String) {
        guard !Task.isCancelled else { return } // We ended it ourselves.
        let error = error as NSError
        Logger.signalling.error(
            "Failed while \(action, privacy: .public): \(error.domain, privacy: .public) \(error.code)"
        )
    }
}

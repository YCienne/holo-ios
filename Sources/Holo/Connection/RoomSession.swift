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

    private(set) var state = JoinState.idle
    /// Whether the call has connected, and isn't over yet. It stays true while
    /// a dropped call comes back, so the figure keeps its place.
    private(set) var isInCall = false
    /// What the other person's app says about itself.
    private(set) var peer = PeerStatus()
    private(set) var microphone = Microphone.on
    /// Whether we send our own movement.
    private(set) var hologram = HologramState.on
    /// How many movement frames arrive each second.
    private(set) var movementRate = 0

    @ObservationIgnored private let server = SignallingServer()
    @ObservationIgnored private var client: SignallingClient?
    @ObservationIgnored private var iceServers: [IceServer] = []
    @ObservationIgnored private var peerConnection: PeerConnection?
    @ObservationIgnored private var movementSender = MovementSender()
    @ObservationIgnored private var attempt: Task<Void, Never>?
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
        stop()
        let clientID = identity.flatMap { $0.room == room ? $0.clientID : nil } ?? UUID()
        identity = (room, clientID)

        state.handle(.started)
        attempt = Task { await run(room, as: clientID) }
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
        state.handle(.left)
        isInCall = false
    }

    private func stop() {
        attempt?.cancel()
        attempt = nil
        slowNotice?.cancel()
        slowNotice = nil
        client?.close()
        client = nil
        closeLeavingConnection()
        closePeerConnection()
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
        await peerConnection?.roundTripTime().map { $0 / 2 }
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

    private func run(_ room: RoomCode, as clientID: UUID) async {
        do {
            // First, because the call is set up differently without it.
            let isAllowed = await Microphone.isAllowed()
            try Task.checkCancellation()
            microphone = isAllowed ? .on : .refused

            noticeSlowServer() // Only now: the question above can take a while.
            try await server.wake()
            try Task.checkCancellation()
            slowNotice?.cancel() // It's awake, so any wait from here isn't that.

            // Before joining, because an offer can arrive straight after.
            iceServers = try await server.iceServers()
            try Task.checkCancellation()

            let client = try SignallingClient(server: server, room: room)
            self.client = client
            defer { client.close() }

            // Listen while `join` is still being sent: for a wrong code the
            // server answers and closes at once, and we'd miss the reason.
            let joining = Task { await sendJoin(as: clientID, over: client) }
            defer { joining.cancel() }

            while state.isActive {
                let message = try await client.nextMessage()
                try Task.checkCancellation()
                handle(.message(message))
                // One message at a time: a candidate must not overtake the
                // offer it belongs to.
                await respond(to: message, over: client)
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

    // MARK: Setting up the call

    private func respond(to message: ServerMessage, over client: SignallingClient) async {
        do {
            switch message {
            case .offer(let sdp):
                let connection = try replacePeerConnection()
                let answer = try await connection.createAnswer(to: sdp)
                try Task.checkCancellation()
                try await client.send(.answer(sdp: answer))
                try Task.checkCancellation()
                listen(to: connection, over: client)
            case .peerJoined:
                // Whoever was in the room first makes the offer.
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
            case .offer, .peerJoined, .answer: handle(.peerConnection(.failed))
            default: break // The call can still connect without one candidate.
            }
        }
    }

    /// A connection that has been through an offer can't be used for another.
    private func replacePeerConnection() throws -> PeerConnection {
        closePeerConnection()
        let connection = try PeerConnection(iceServers: iceServers, sendsVoice: microphone != .refused)
        connection.isMuted = microphone == .muted // Also after they rejoin.
        peerConnection = connection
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
                    handle(.peerConnection(state))
                case .controlOpened:
                    // They assume it's on until told otherwise.
                    connection.send(.hologram(hologram))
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
            let clock = ContinuousClock()
            var start = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                let now = clock.now
                movementRate = connection.movement.rate(over: now - start)
                start = now
            }
        }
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

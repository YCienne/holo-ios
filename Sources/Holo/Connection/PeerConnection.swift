import Foundation
import HoloCore
import WebRTC

/// Wraps WebRTC's peer connection, so the rest of the app never imports WebRTC.
@MainActor
final class PeerConnection {
    enum Event: Sendable {
        /// A way to reach this phone, to pass on to the other side.
        case candidate(IceCandidate)
        case state(PeerConnectionState)
        /// We can send on `control` from now on.
        case controlOpened
        case control(ControlMessage)
    }

    enum Failure: Error {
        case notCreated
        case channelNotCreated
        case noDescription
    }

    /// What happens on the connection, in order. Events wait here until
    /// someone reads them, and the stream ends when the connection closes.
    let events: AsyncStream<Event>
    /// The other person's movement. It doesn't go through `events`, because
    /// only the newest matters.
    let movement: MovementFeed

    private let factory: RTCPeerConnectionFactory
    private let connection: RTCPeerConnection
    // WebRTC only keeps a weak reference to its delegate.
    private let observer: Observer
    private let channels: DataChannelObserver
    /// Nil when we may not use the microphone.
    private let voice: RTCAudioTrack?

    init(iceServers: [IceServer], sendsVoice: Bool) throws {
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan // The format browsers use.
        configuration.iceServers = iceServers.map {
            RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential)
        }

        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        let movement = MovementFeed()
        let channels = DataChannelObserver(continuation, movement: movement)
        let observer = Observer(continuation, channels: channels)
        // No video encoder or decoder: Holo never sends or shows a video.
        let factory: RTCPeerConnectionFactory
        if sendsVoice {
            Microphone.prepareForCall()
            factory = RTCPeerConnectionFactory(encoderFactory: nil, decoderFactory: nil)
        } else {
            // WebRTC's own audio always opens the microphone, so without
            // permission only play.
            factory = RTCPeerConnectionFactory(
                encoderFactory: nil, decoderFactory: nil, audioDevice: PlaybackAudioDevice()
            )
        }
        guard let connection = factory.peerConnection(
            with: configuration,
            constraints: Self.noConstraints,
            delegate: observer
        ) else { throw Failure.notCreated }

        self.events = events
        self.observer = observer
        self.movement = movement
        self.channels = channels
        self.factory = factory
        self.connection = connection

        // Before any offer or answer, because those only describe what exists.
        if sendsVoice {
            let source = factory.audioSource(with: Self.noConstraints)
            let voice = factory.audioTrack(with: source, trackId: "voice")
            guard connection.add(voice, streamIds: ["holo"]) != nil else { throw Failure.notCreated }
            self.voice = voice
        } else {
            voice = nil
        }
    }

    /// Creates both data channels, then describes them in an offer.
    ///
    /// The channels come first because an offer only includes what already exists.
    func createOffer() async throws -> String {
        // Without our voice, the offer would have no audio at all, and theirs
        // couldn't arrive.
        if voice == nil {
            let listenOnly = RTCRtpTransceiverInit()
            listenOnly.direction = .recvOnly
            connection.addTransceiver(of: .audio, init: listenOnly)
        }

        let movement = RTCDataChannelConfiguration()
        // A late movement frame is worthless, so never wait for it or resend it.
        movement.isOrdered = false
        movement.maxRetransmits = 0
        try addChannel("movement", movement)

        let control = RTCDataChannelConfiguration()
        control.isOrdered = true
        try addChannel("control", control)

        let offer = try await description { connection.offer(for: Self.noConstraints, completionHandler: $0) }
        try await apply { connection.setLocalDescription(RTCSessionDescription(type: .offer, sdp: offer), completionHandler: $0) }
        return offer
    }

    func createAnswer(to offer: String) async throws -> String {
        try await apply { connection.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer), completionHandler: $0) }
        let answer = try await description { connection.answer(for: Self.noConstraints, completionHandler: $0) }
        try await apply { connection.setLocalDescription(RTCSessionDescription(type: .answer, sdp: answer), completionHandler: $0) }
        return answer
    }

    func accept(answer: String) async throws {
        try await apply { connection.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer), completionHandler: $0) }
    }

    func add(_ candidate: IceCandidate) async throws {
        // Empty marks the end of the list, and isn't a place to connect to.
        guard !candidate.candidate.isEmpty else { return }
        let candidate = RTCIceCandidate(
            sdp: candidate.candidate,
            sdpMLineIndex: Int32(candidate.sdpMLineIndex ?? 0),
            sdpMid: candidate.sdpMid
        )
        try await apply { connection.add(candidate, completionHandler: $0) }
    }

    /// A muted track sends silence, so there's nothing to negotiate again.
    var isMuted = false {
        didSet { voice?.isEnabled = !isMuted }
    }

    /// Returns whether it was handed over, which needs `control` to be open.
    @discardableResult
    func send(_ message: ControlMessage) -> Bool {
        channels.send(message)
    }

    /// Drops the message if `movement` isn't open or can't keep up.
    func sendMovement(_ message: String) {
        channels.sendMovement(message)
    }

    func networkReading() async -> NetworkReading {
        await withCheckedContinuation { continuation in
            connection.statistics { @Sendable report in
                // WebRTC tests many routes and reports them all. Only the one
                // that carries the call matters.
                let transport = report.statistics.values.first { $0.type == "transport" }
                let route = (transport?.values["selectedCandidatePairId"] as? String).flatMap { report.statistics[$0] }
                let seconds = route?.values["currentRoundTripTime"] as? Double
                // The other side's report on what it got from us. What we get
                // from them says nothing about what we can send.
                let voice = report.statistics.values.first {
                    $0.type == "remote-inbound-rtp" && $0.values["kind"] as? String == "audio"
                }
                continuation.resume(returning: NetworkReading(
                    roundTrip: seconds.map { $0 * 1000 },
                    voiceLoss: (voice?.values["fractionLost"] as? NSNumber)?.doubleValue
                ))
            }
        }
    }

    /// How loud our voice is right now, from 0 to 1.
    func voiceLoudness() async -> Float {
        await withCheckedContinuation { continuation in
            connection.statistics { @Sendable report in
                let voice = report.statistics.values.first {
                    $0.type == "media-source" && $0.values["kind"] as? String == "audio"
                }
                continuation.resume(returning: (voice?.values["audioLevel"] as? NSNumber)?.floatValue ?? 0)
            }
        }
    }

    func close() {
        channels.close()
        connection.close()
        observer.finish()
    }

    private func addChannel(_ label: String, _ configuration: RTCDataChannelConfiguration) throws {
        guard let channel = connection.dataChannel(forLabel: label, configuration: configuration) else {
            throw Failure.channelNotCreated
        }
        channels.add(channel)
    }

    private static var noConstraints: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    }

    // WebRTC calls back on its own threads. Without `@Sendable`, Swift would
    // treat these closures as main-actor code and crash there.

    private func description(
        _ start: (@escaping @Sendable (RTCSessionDescription?, (any Error)?) -> Void) -> Void
    ) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            start { description, error in
                if let description {
                    continuation.resume(returning: description.sdp)
                } else {
                    continuation.resume(throwing: error ?? Failure.noDescription)
                }
            }
        }
    }

    private func apply(_ start: (@escaping @Sendable ((any Error)?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            start { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

/// Passes WebRTC's callbacks, which arrive on its own thread, to the stream.
private final class Observer: NSObject, RTCPeerConnectionDelegate, Sendable {
    private let continuation: AsyncStream<PeerConnection.Event>.Continuation
    private let channels: DataChannelObserver

    init(_ continuation: AsyncStream<PeerConnection.Event>.Continuation, channels: DataChannelObserver) {
        self.continuation = continuation
        self.channels = channels
    }

    func finish() {
        continuation.finish()
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        continuation.yield(.candidate(IceCandidate(
            candidate: candidate.sdp,
            sdpMid: candidate.sdpMid,
            sdpMLineIndex: UInt16(exactly: candidate.sdpMLineIndex)
        )))
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        switch newState {
        case .connected: continuation.yield(.state(.connected))
        case .disconnected: continuation.yield(.state(.disconnected))
        case .failed: continuation.yield(.state(.failed))
        case .new, .connecting, .closed: break
        @unknown default: break
        }
    }

    /// The other side made the offer, so it made the channels too.
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        channels.add(dataChannel)
    }

    // Required by the protocol, but not needed here.
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
}

import Foundation
import WebRTC

/// Wraps WebRTC's peer connection, so the rest of the app never imports WebRTC.
@MainActor
final class PeerConnection {
    enum Failure: LocalizedError {
        case notCreated
        case channelNotCreated(String)
        case noOffer(String)

        var errorDescription: String? {
            switch self {
            case .notCreated: "The peer connection could not be created."
            case .channelNotCreated(let label): "The \(label) channel could not be created."
            case .noOffer(let reason): "No offer was created: \(reason)"
            }
        }
    }

    private let factory: RTCPeerConnectionFactory
    private let connection: RTCPeerConnection
    private var channels: [RTCDataChannel] = []

    init() throws {
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan // The format browsers use.

        let factory = RTCPeerConnectionFactory()
        guard let connection = factory.peerConnection(
            with: configuration,
            constraints: Self.noConstraints,
            delegate: nil
        ) else { throw Failure.notCreated }

        self.factory = factory
        self.connection = connection
    }

    /// Creates both data channels, then describes them in an offer.
    ///
    /// The channels come first because an offer only includes what already exists.
    func createOffer() async throws -> String {
        let movement = RTCDataChannelConfiguration()
        // A late movement frame is worthless, so never wait for it or resend it.
        movement.isOrdered = false
        movement.maxRetransmits = 0
        try addChannel("movement", movement)

        let control = RTCDataChannelConfiguration()
        control.isOrdered = true
        try addChannel("control", control)

        return try await withCheckedThrowingContinuation { continuation in
            // WebRTC calls back on its own thread. Without `@Sendable`, Swift
            // would treat this closure as main-actor code and crash there.
            connection.offer(for: Self.noConstraints) { @Sendable description, error in
                if let description {
                    continuation.resume(returning: description.sdp)
                } else {
                    let reason = error?.localizedDescription ?? "no reason given"
                    continuation.resume(throwing: Failure.noOffer(reason))
                }
            }
        }
    }

    func close() {
        for channel in channels { channel.close() }
        channels = []
        connection.close()
    }

    private func addChannel(_ label: String, _ configuration: RTCDataChannelConfiguration) throws {
        guard let channel = connection.dataChannel(forLabel: label, configuration: configuration) else {
            throw Failure.channelNotCreated(label)
        }
        channels.append(channel)
    }

    private static var noConstraints: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    }
}

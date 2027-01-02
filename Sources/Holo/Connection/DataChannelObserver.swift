import Foundation
import HoloCore
import os
import WebRTC

/// Holds a connection's two data channels and passes on what happens on them.
///
/// WebRTC calls this on its own threads, so the channels are behind a lock.
/// Never call a channel while holding it: the call waits for WebRTC's thread,
/// which may itself be waiting here for the lock.
final class DataChannelObserver: NSObject, RTCDataChannelDelegate, Sendable {
    private struct Channels {
        var movement: RTCDataChannel?
        var control: RTCDataChannel?
        var controlHasOpened = false
        var isClosed = false
    }

    private static let mostWaitingBytes: UInt64 = 8 * 1024

    private let channels = OSAllocatedUnfairLock(uncheckedState: Channels())
    private let continuation: AsyncStream<PeerConnection.Event>.Continuation
    private let movement: MovementFeed

    init(_ continuation: AsyncStream<PeerConnection.Event>.Continuation, movement: MovementFeed) {
        self.continuation = continuation
        self.movement = movement
    }

    /// Call as soon as a channel exists: one doesn't keep messages for a
    /// delegate that comes later.
    func add(_ channel: RTCDataChannel) {
        let label = channel.label
        let isWanted = channels.withLockUnchecked { channels in
            guard !channels.isClosed else { return false }
            switch label {
            case "movement" where channels.movement == nil: channels.movement = channel
            case "control" where channels.control == nil: channels.control = channel
            default: return false
            }
            return true
        }
        guard isWanted else {
            Logger.channels.error("Closed a data channel this app doesn't use")
            channel.close()
            return
        }
        channel.delegate = self
        // The other side's channel can be open before we have a delegate on it.
        dataChannelDidChangeState(channel)
    }

    /// Returns whether the message was handed over. It can't be while `control`
    /// isn't open.
    @discardableResult
    func send(_ message: ControlMessage) -> Bool {
        let control = channels.withLockUnchecked { $0.control }
        guard let control, control.readyState == .open else { return false }
        do {
            let data = Data(try message.encoded().utf8)
            return control.sendData(RTCDataBuffer(data: data, isBinary: false))
        } catch {
            Logger.channels.error("Couldn't encode a control message")
            return false
        }
    }

    func sendMovement(_ message: String) {
        let movement = channels.withLockUnchecked { $0.movement }
        guard let movement, movement.readyState == .open else { return }
        // A few frames are already waiting, so the network can't keep up. More
        // would arrive too late to use, and take room from the voice.
        guard movement.bufferedAmount < Self.mostWaitingBytes else { return }
        _ = movement.sendData(RTCDataBuffer(data: Data(message.utf8), isBinary: false))
    }

    func close() {
        let open = channels.withLockUnchecked { channels in
            defer { channels = Channels(isClosed: true) }
            return [channels.movement, channels.control].compactMap { $0 }
        }
        for channel in open {
            channel.delegate = nil
            channel.close()
        }
    }

    // MARK: RTCDataChannelDelegate

    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        guard dataChannel.label == "control", dataChannel.readyState == .open else { return }
        let isFirstTime = channels.withLockUnchecked { channels in
            defer { channels.controlHasOpened = true }
            return !channels.controlHasOpened && !channels.isClosed
        }
        if isFirstTime { continuation.yield(.controlOpened) }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        // Every message in the protocol is text.
        guard !buffer.isBinary else { return }
        let text = String(decoding: buffer.data, as: UTF8.self)
        switch dataChannel.label {
        case "movement":
            movement.receive(text)
        case "control":
            do {
                continuation.yield(.control(try ControlMessage(parsing: text)))
            } catch {
                // Not the message itself: it comes from the other person.
                Logger.channels.error("Dropped a control message that isn't in the protocol")
            }
        default:
            break
        }
    }
}

extension Logger {
    static let channels = Logger(subsystem: "io.github.ycienne.holo", category: "channels")
}

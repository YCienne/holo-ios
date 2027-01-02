import AudioToolbox
import AVFAudio
import WebRTC
import os

/// Plays the other person's voice, and has no microphone input at all.
///
/// WebRTC's own audio always prepares the microphone, even to only listen, and
/// iOS closes an app that does that without asking for permission.
///
/// `@unchecked Sendable`: WebRTC calls this from a single thread of its own.
/// Notifications arrive on other threads, and only touch `resumeTarget`, which
/// has a lock. The sound itself only reads `VoiceSource`, which never changes.
final class PlaybackAudioDevice: NSObject, RTCAudioDevice, @unchecked Sendable {
    /// What we ask WebRTC for. The audio unit converts it to whatever the
    /// loudspeaker or headphones use, so plugging them in changes nothing here.
    private static let sampleRate = 48_000.0
    private static let bufferDuration = 0.02
    private static let bytesPerFrame = UInt32(MemoryLayout<Int16>.size)
    /// iOS can ask for this much at once while the screen is locked.
    private static let maximumFrames: UInt32 = 4096
    /// An audio unit plays what arrives on its element 0.
    private static let outputElement: AudioUnitElement = 0

    private static let logger = Logger(subsystem: "io.github.ycienne.holo", category: "audio")

    /// Hands WebRTC's sound to the audio unit's callback.
    private final class VoiceSource {
        let read: RTCAudioDeviceGetPlayoutDataBlock

        init(_ read: @escaping RTCAudioDeviceGetPlayoutDataBlock) {
            self.read = read
        }
    }

    private struct AudioError: Error {
        let step: String
        let status: OSStatus
    }

    private var delegate: (any RTCAudioDeviceDelegate)?
    private var source: VoiceSource?
    private var audioUnit: AudioUnit?
    private var interruptions: (any NSObjectProtocol)?
    /// How a notification reaches WebRTC's thread. Set only while playing.
    private let resumeTarget = OSAllocatedUnfairLock<(any RTCAudioDeviceDelegate)?>(uncheckedState: nil)

    // MARK: Starting and stopping, all called by WebRTC

    private(set) var isPlaying = false
    var isInitialized: Bool { delegate != nil }
    var isPlayoutInitialized: Bool { audioUnit != nil }

    func initialize(with delegate: any RTCAudioDeviceDelegate) -> Bool {
        self.delegate = delegate
        source = VoiceSource(delegate.getPlayoutData)
        return true
    }

    func terminateDevice() -> Bool {
        _ = stopPlayout()
        source = nil
        delegate = nil
        return true
    }

    func initializePlayout() -> Bool {
        guard audioUnit == nil else { return true }
        guard let source else { return false }
        do {
            // Before preparing the audio unit, so it never sees another setting.
            // Playback uses the loudspeaker, and is heard when the phone is on silent.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            audioUnit = try Self.makeAudioUnit(playing: source)
            return true
        } catch {
            log(error)
            return false
        }
    }

    func startPlayout() -> Bool {
        guard !isPlaying else { return true }
        do {
            try startAudio()
        } catch {
            log(error)
            releaseAudio()
            return false
        }
        isPlaying = true
        resumeTarget.withLockUnchecked { $0 = delegate }
        interruptions = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { [weak self] notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.ended.rawValue else { return }
            self?.interruptionEnded()
        }
        return true
    }

    func stopPlayout() -> Bool {
        if let interruptions { NotificationCenter.default.removeObserver(interruptions) }
        interruptions = nil
        // Removing the observer doesn't wait for a notification that is already
        // being handled. This does, and WebRTC's thread can go away after we return.
        resumeTarget.withLockUnchecked { $0 = nil }

        if let audioUnit {
            // Waits for a callback that is still running, so `source` is free after this.
            AudioOutputUnitStop(audioUnit)
            AudioUnitUninitialize(audioUnit)
            AudioComponentInstanceDispose(audioUnit)
        }
        audioUnit = nil

        if isPlaying {
            isPlaying = false
            releaseAudio()
        }
        return true
    }

    /// Lets the music or podcast we interrupted carry on.
    private func releaseAudio() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            log(error)
        }
    }

    private func startAudio() throws {
        guard let audioUnit else { throw AudioError(step: "find the audio unit", status: kAudioUnitErr_Uninitialized) }
        try AVAudioSession.sharedInstance().setActive(true)
        try Self.check("start", AudioOutputUnitStart(audioUnit))
    }

    /// Called on whatever thread iOS uses for the notification, so it only
    /// passes the news on to WebRTC's thread.
    private func interruptionEnded() {
        resumeTarget.withLockUnchecked { target in
            target?.dispatchAsync { [weak self] in self?.resumeAudio() }
        }
    }

    /// iOS stops our sound for a phone call or an alarm, and leaves it to us to
    /// start it again.
    private func resumeAudio() {
        guard isPlaying else { return } // The call ended in the meantime.
        delegate?.notifyAudioOutputInterrupted() // The sound may use a new thread now.
        do {
            try startAudio()
        } catch {
            log(error)
        }
    }

    // MARK: The audio unit

    private static func makeAudioUnit(playing source: VoiceSource) throws -> AudioUnit {
        // RemoteIO plays by default, and only records if its input is turned
        // on. We never do that.
        var kind = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_RemoteIO,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        var created: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &kind) else {
            throw AudioError(step: "find the output", status: kAudioUnitErr_NoConnection)
        }
        try check("create", AudioComponentInstanceNew(component, &created))
        guard let unit = created else {
            throw AudioError(step: "create", status: kAudioUnitErr_NoConnection)
        }

        do {
            var format = AudioStreamBasicDescription(
                mSampleRate: sampleRate,
                mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                mBytesPerPacket: bytesPerFrame,
                mFramesPerPacket: 1,
                mBytesPerFrame: bytesPerFrame,
                mChannelsPerFrame: 1,
                mBitsPerChannel: bytesPerFrame * 8,
                mReserved: 0
            )
            try check("set the format", AudioUnitSetProperty(
                unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, outputElement,
                &format, UInt32(MemoryLayout.size(ofValue: format))
            ))

            var frames = maximumFrames
            try check("set the buffer size", AudioUnitSetProperty(
                unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, outputElement,
                &frames, UInt32(MemoryLayout.size(ofValue: frames))
            ))

            // Runs on iOS's audio thread, which mustn't wait for anything, so it
            // only passes the request on. The device keeps `source` alive until
            // the unit is gone.
            var callback = AURenderCallbackStruct(
                inputProc: { source, flags, time, element, frames, buffers in
                    guard let buffers else { return noErr }
                    let source = Unmanaged<VoiceSource>.fromOpaque(source).takeUnretainedValue()
                    return source.read(flags, time, Int(element), frames, buffers)
                },
                inputProcRefCon: Unmanaged.passUnretained(source).toOpaque()
            )
            try check("set the callback", AudioUnitSetProperty(
                unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, outputElement,
                &callback, UInt32(MemoryLayout.size(ofValue: callback))
            ))

            try check("initialize", AudioUnitInitialize(unit))
            return unit
        } catch {
            AudioComponentInstanceDispose(unit)
            throw error
        }
    }

    private static func check(_ step: String, _ status: OSStatus) throws {
        guard status == noErr else { throw AudioError(step: step, status: status) }
    }

    private func log(_ error: any Error) {
        if let error = error as? AudioError {
            Self.logger.error("Voice playback couldn't \(error.step, privacy: .public): \(error.status)")
        } else {
            let error = error as NSError
            Self.logger.error("Voice playback failed: \(error.domain, privacy: .public) \(error.code)")
        }
    }

    // MARK: What WebRTC asks about the sound

    var deviceOutputSampleRate: Double { Self.sampleRate }
    var outputIOBufferDuration: TimeInterval { Self.bufferDuration }
    var outputNumberOfChannels: Int { 1 }
    var outputLatency: TimeInterval { AVAudioSession.sharedInstance().outputLatency }

    // MARK: Recording, which this device can't do

    // WebRTC asks for an input format even if it never records.
    var deviceInputSampleRate: Double { Self.sampleRate }
    var inputIOBufferDuration: TimeInterval { Self.bufferDuration }
    var inputNumberOfChannels: Int { 1 }
    var inputLatency: TimeInterval { 0 }

    var isRecordingInitialized: Bool { false }
    var isRecording: Bool { false }
    func initializeRecording() -> Bool { false }
    func startRecording() -> Bool { false }
    func stopRecording() -> Bool { true }
}

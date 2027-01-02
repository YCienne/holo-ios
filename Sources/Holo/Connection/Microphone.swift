import AVFAudio
import WebRTC

/// Whether the other person can hear us.
enum Microphone {
    case on
    case muted
    /// The user said no. Only the Settings app can change that.
    case refused

    /// Asks the first time, and remembers the answer after that.
    static func isAllowed() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Plays through the loudspeaker, because the phone is held out in front,
    /// with the system's echo cancelling, so they don't hear themselves.
    static func prepareForCall() {
        let configuration = RTCAudioSessionConfiguration.webRTC()
        configuration.category = AVAudioSession.Category.playAndRecord.rawValue
        configuration.categoryOptions = [.defaultToSpeaker, .allowBluetoothHFP]
        configuration.mode = AVAudioSession.Mode.videoChat.rawValue
        RTCAudioSessionConfiguration.setWebRTC(configuration)
    }
}

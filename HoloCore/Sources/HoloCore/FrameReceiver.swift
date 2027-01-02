/// Reads `pose` messages and drops the ones that arrive late.
///
/// Use a new one for each connection: `seq` keeps counting while a hologram is
/// paused, but can start again after the other person rejoins.
public struct FrameReceiver: Sendable {
    private var lastSeq: Int?

    public init() {}

    /// Returns nil for a frame that isn't newer than the last one. Losing some
    /// is normal, because `movement` doesn't keep messages in order. Throws if
    /// the message isn't valid.
    public mutating func receive(_ text: String) throws(MessageError) -> PoseFrame? {
        let frame = try PoseFrame(parsing: text)
        // By `seq` and not by time, because the two devices' clocks differ.
        if let lastSeq, frame.seq <= lastSeq { return nil }
        lastSeq = frame.seq
        return frame
    }
}

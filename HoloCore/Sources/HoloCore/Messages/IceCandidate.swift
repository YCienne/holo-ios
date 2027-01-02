/// One network address where a phone or browser might be reachable, in the
/// shape of the browser's `RTCIceCandidate.toJSON()`.
public struct IceCandidate: Codable, Equatable, Sendable {
    /// Empty when the sender has no more candidates.
    public var candidate: String
    public var sdpMid: String?
    /// 16 bits, as in the browser, so an impossible index is rejected.
    public var sdpMLineIndex: UInt16?
    public var usernameFragment: String?

    public init(
        candidate: String,
        sdpMid: String? = nil,
        sdpMLineIndex: UInt16? = nil,
        usernameFragment: String? = nil
    ) {
        self.candidate = candidate
        self.sdpMid = sdpMid
        self.sdpMLineIndex = sdpMLineIndex
        self.usernameFragment = usernameFragment
    }
}

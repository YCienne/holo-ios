/// What the other person's app has said about itself on this connection.
public struct PeerStatus: Equatable, Sendable {
    /// Why the figure isn't moving.
    public enum Notice: Equatable, Sendable {
        case reconnecting
        case hologramPaused
        case weakConnection
        case noMovement
    }

    public private(set) var hologram = HologramState.on
    public private(set) var quality = QualityLevel.normal

    /// Use a new one for each connection: they say where they stand each time
    /// `control` opens.
    public init() {}

    public mutating func handle(_ message: ControlMessage) {
        switch message {
        case .hologram(let state): hologram = state
        case .quality(let level): quality = level
        case .bye: break
        }
    }

    /// What to tell the user, or nil when all is well. Only the most useful one:
    /// a lost connection explains everything else.
    public func notice(in state: JoinState, isIdle: Bool) -> Notice? {
        guard state == .inCall else { return state.isActive ? .reconnecting : nil }
        if hologram == .off { return .hologramPaused }
        if quality == .frozen { return .weakConnection }
        return isIdle ? .noMovement : nil
    }
}

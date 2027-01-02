/// Decides when to try a dropped call again, and when to give up. The numbers
/// are the web app's, so that both sides act alike.
///
/// Trying again means joining the room again. The other side then hears that we
/// arrived, and offers over a new connection, as at the start of the call.
///
/// All times are in milliseconds.
public struct Reconnection: Sendable {
    public enum Action: Equatable, Sendable {
        case rejoin
        case giveUp
    }

    /// WebRTC often gets over a short drop by itself, which is quicker.
    public static let selfRecovery = 3000.0
    /// How long one attempt gets.
    public static let attempt = 8000.0
    /// Keeps an attempt that fails at once from being repeated in a tight loop.
    public static let retryDelay = 1000.0
    /// From the moment the call dropped.
    public static let giveUp = 30_000.0

    private var rejoinAt: Double?
    private var giveUpAt: Double?

    public init() {}

    /// Whether the call has dropped and isn't back yet.
    public var isActive: Bool { giveUpAt != nil }

    /// When to ask for `due` again, or nil when there's nothing to wait for.
    public var nextDue: Double? {
        guard let giveUpAt else { return nil }
        return min(rejoinAt ?? giveUpAt, giveUpAt)
    }

    public mutating func connected() {
        self = Reconnection()
    }

    public mutating func disconnected(at now: Double) {
        if !isActive { rejoin(after: Self.selfRecovery, from: now) }
    }

    public mutating func failed(at now: Double) {
        rejoin(after: isActive ? Self.retryDelay : 0, from: now)
    }

    /// The other side is back, so give this attempt its full time. It also keeps
    /// the two sides from interrupting each other by rejoining in turns.
    public mutating func peerReturned(at now: Double) {
        rejoin(after: Self.attempt, from: now)
    }

    /// A call that is up doesn't need the server, so this only matters while
    /// reconnecting.
    public mutating func serverClosed(at now: Double) {
        if isActive { rejoin(after: Self.retryDelay, from: now) }
    }

    /// What to do now, if anything.
    public mutating func due(at now: Double) -> Action? {
        if let giveUpAt, now >= giveUpAt {
            self = Reconnection()
            return .giveUp
        }
        guard let rejoinAt, now >= rejoinAt else { return nil }
        self.rejoinAt = now + Self.attempt
        return .rejoin
    }

    private mutating func rejoin(after delay: Double, from now: Double) {
        rejoinAt = now + delay
        // A failed attempt doesn't give the call more time.
        if giveUpAt == nil { giveUpAt = now + Self.giveUp }
    }
}

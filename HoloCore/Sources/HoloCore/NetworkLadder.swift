/// How the network is doing. Nil means not known yet, which isn't the same as
/// good.
public struct NetworkReading: Equatable, Sendable {
    /// Milliseconds there and back.
    public var roundTrip: Double?
    /// The share of our recent voice packets that never arrived, from 0 to 1.
    public var voiceLoss: Double?

    public init(roundTrip: Double?, voiceLoss: Double?) {
        self.roundTrip = roundTrip
        self.voiceLoss = voiceLoss
    }
}

/// Our step on the weak network ladder. It reduces movement, to leave room for
/// the voice. The numbers are the web app's.
public struct NetworkLadder: Sendable {
    private struct Limits {
        let roundTrip: Double
        let voiceLoss: Double

        /// One bad number is enough to call the connection weak.
        func arePassed(by reading: NetworkReading) -> Bool {
            (reading.roundTrip ?? 0) >= roundTrip || (reading.voiceLoss ?? 0) >= voiceLoss
        }
    }

    // A call through the relay takes 340 to 400 ms while working fine, so the
    // limits have to sit well above that.
    private static let enterReduced = Limits(roundTrip: 600, voiceLoss: 0.05)
    private static let enterFrozen = Limits(roundTrip: 1200, voiceLoss: 0.15)
    // Stricter, or a connection around a limit would switch back and forth.
    private static let leaveReduced = Limits(roundTrip: 450, voiceLoss: 0.03)
    private static let leaveFrozen = Limits(roundTrip: 900, voiceLoss: 0.1)

    /// Quick to step down, to protect the voice, and slow to step up, so that a
    /// short good spell isn't taken for a recovery.
    public static let readingsToStepDown = 3
    public static let readingsToStepUp = 10

    public private(set) var level: QualityLevel
    // Counted separately, so that a very bad connection goes straight to frozen.
    private var pastReduced = 0
    private var pastFrozen = 0
    private var good = 0

    public init(level: QualityLevel = .normal) {
        self.level = level
    }

    /// Call with one reading a second.
    public mutating func add(_ reading: NetworkReading) {
        // Knowing nothing says neither good nor bad, but it does break a run.
        guard reading.roundTrip != nil || reading.voiceLoss != nil else {
            self = NetworkLadder(level: level)
            return
        }
        pastReduced = Self.enterReduced.arePassed(by: reading) ? pastReduced + 1 : 0
        pastFrozen = Self.enterFrozen.arePassed(by: reading) ? pastFrozen + 1 : 0
        good = canLeave(with: reading) ? good + 1 : 0

        if level != .frozen, pastFrozen >= Self.readingsToStepDown {
            self = NetworkLadder(level: .frozen)
        } else if level == .normal, pastReduced >= Self.readingsToStepDown {
            // These readings may already be part of a run towards frozen.
            let pastFrozen = self.pastFrozen
            self = NetworkLadder(level: .reduced)
            self.pastFrozen = pastFrozen
        } else if good >= Self.readingsToStepUp {
            self = NetworkLadder(level: level == .frozen ? .reduced : .normal)
        }
    }

    private func canLeave(with reading: NetworkReading) -> Bool {
        switch level {
        case .normal: false
        case .reduced: !Self.leaveReduced.arePassed(by: reading)
        case .frozen: !Self.leaveFrozen.arePassed(by: reading)
        }
    }
}

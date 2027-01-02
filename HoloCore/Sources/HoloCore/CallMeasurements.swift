import Foundation

/// How a call is doing during one second.
public struct CallSample: Equatable, Sendable {
    public enum Heat: Int, Comparable, Sendable {
        case normal, warm, hot, critical

        public static func < (a: Heat, b: Heat) -> Bool { a.rawValue < b.rawValue }
    }

    /// Times the screen was drawn.
    public var framesDrawn: Int
    /// Movement frames that arrived.
    public var movementFrames: Int
    /// Milliseconds from our camera seeing something to sending it, or nil
    /// while we don't send.
    public var tracking: Double?
    /// Milliseconds from the other device to this one: half the round trip.
    public var network: Double?
    /// Milliseconds that playback waits to keep movement even.
    public var playbackWait: Double?
    public var heat: Heat
    /// From 0 to 1.
    public var battery: Double?

    public init(
        framesDrawn: Int, movementFrames: Int, tracking: Double? = nil, network: Double?, playbackWait: Double?,
        heat: Heat, battery: Double?
    ) {
        self.tracking = tracking
        self.framesDrawn = framesDrawn
        self.movementFrames = movementFrames
        self.network = network
        self.playbackWait = playbackWait
        self.heat = heat
        self.battery = battery
    }
}

/// Collects one sample a second, and sums them up as a table for
/// `docs/measurements.md`. It holds numbers about the call, and no movement.
public struct CallMeasurements: Equatable, Sendable {
    public private(set) var samples: [CallSample] = []

    public init() {}

    public mutating func add(_ sample: CallSample) {
        samples.append(sample)
    }

    public var report: String {
        guard let first = samples.first, let last = samples.last else { return "Nothing was measured." }
        let drawn = samples.map(\.framesDrawn).sorted()
        let batteryUsed = first.battery.flatMap { start in last.battery.map { (start - $0) * 100 } }
        // One in twenty seconds was this slow or slower. The very slowest would
        // only show the moment the call started.
        let slow = drawn[drawn.count / 20]
        let rows = [
            ("Measured for", "\(samples.count / 60) min \(samples.count % 60) s"),
            ("Frames drawn a second", "\(average(samples.map { Double($0.framesDrawn) }, "")), slowest 5%: \(slow)"),
            ("Movement frames a second", average(samples.map { Double($0.movementFrames) }, "")),
            ("My tracking", average(samples.compactMap(\.tracking), " ms")),
            ("Network, one way", average(samples.compactMap(\.network), " ms")),
            ("Playback wait", average(samples.compactMap(\.playbackWait), " ms")),
            ("Heat, start / highest", "\(first.heat) / \(samples.map(\.heat).max() ?? first.heat)"),
            ("Battery used", batteryUsed.map { "\(Int($0.rounded()))%" } ?? "unknown"),
        ]
        return (["| What | Result |", "| --- | --- |"] + rows.map { "| \($0) | \($1) |" }).joined(separator: "\n")
    }

    private func average(_ values: [Double], _ unit: String) -> String {
        // Turning a number that isn't finite into an Int would end the app.
        let values = values.filter(\.isFinite)
        guard !values.isEmpty else { return "unknown" }
        return "\(Int((values.reduce(0, +) / Double(values.count)).rounded()))\(unit)"
    }
}

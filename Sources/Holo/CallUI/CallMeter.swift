import HoloCore
import SwiftUI

/// Measures a call while it runs, for docs/measurements.md.
@MainActor
@Observable
final class CallMeter {
    private(set) var latest: CallSample?
    private(set) var report: String?
    private(set) var isRunning = false
    /// What was measured: the figure and the camera's format.
    private(set) var setup = ""
    @ObservationIgnored private var measurements = CallMeasurements()
    @ObservationIgnored private var work: Task<Void, Never>?

    func start(_ session: RoomSession, _ room: RoomScene, _ body: BodyTracker) {
        stop()
        report = nil
        measurements = CallMeasurements()
        isRunning = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        work = Task {
            let clock = ContinuousClock()
            var start = clock.now
            var drawn = room.framesDrawn
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                let network = await session.networkDelay()
                guard !Task.isCancelled else { return }
                let now = clock.now
                let seconds = (now - start) / .seconds(1)
                let sample = CallSample(
                    framesDrawn: Int((Double(room.framesDrawn - drawn) / seconds).rounded()),
                    movementFrames: session.movementRate,
                    tracking: room.trackingDelay ?? body.delay,
                    network: network,
                    playbackWait: session.playbackWait,
                    heat: Self.heat,
                    battery: Self.battery
                )
                start = now
                drawn = room.framesDrawn
                measurements.add(sample)
                setup = "\(room.showsCharacter ? "Character" : "Points") · Camera \(room.cameraFormat)"
                latest = sample
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        work?.cancel()
        work = nil
        isRunning = false
        latest = nil
        report = setup + "\n\n" + measurements.report
        UIDevice.current.isBatteryMonitoringEnabled = false
    }

    private static var heat: CallSample.Heat {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .normal
        case .fair: .warm
        case .serious: .hot
        case .critical: .critical
        @unknown default: .critical
        }
    }

    private static var battery: Double? {
        let level = UIDevice.current.batteryLevel
        return level < 0 ? nil : Double(level) // Negative means unknown.
    }
}

/// Shows the numbers while they are measured, and then the table to share.
struct CallMeterView: View {
    let meter: CallMeter

    var body: some View {
        if let sample = meter.latest {
            Text("""
                Drawn \(sample.framesDrawn)/s · Movement \(sample.movementFrames)/s
                My tracking \(text(sample.tracking))
                Network \(text(sample.network)) · Wait \(text(sample.playbackWait))
                \(meter.setup)
                Heat \("\(sample.heat)")
                """)
                .font(.caption.monospacedDigit())
                .padding(10)
                .background(.regularMaterial, in: .rect(cornerRadius: 12))
        } else if let report = meter.report {
            ShareLink("Share the measurements", item: report)
                .buttonStyle(.bordered)
                .background(.regularMaterial, in: .capsule)
        }
    }

    private func text(_ milliseconds: Double?) -> String {
        milliseconds.map { "\(Int($0.rounded())) ms" } ?? "unknown"
    }
}

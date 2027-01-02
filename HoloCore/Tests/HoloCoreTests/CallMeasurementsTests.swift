import HoloCore
import Testing

@Suite("Measuring a call")
struct CallMeasurementsTests {
    private func sample(drawn: Int = 60, network: Double? = 40, heat: CallSample.Heat = .normal, battery: Double? = 0.8) -> CallSample {
        CallSample(framesDrawn: drawn, movementFrames: 30, network: network, playbackWait: 35, heat: heat, battery: battery)
    }

    @Test("Sums up a call as a table")
    func report() {
        var measurements = CallMeasurements()
        for second in 0..<100 {
            measurements.add(sample(
                drawn: second < 10 ? 40 : 60,
                network: second.isMultiple(of: 2) ? 40 : 60,
                heat: second == 50 ? .hot : .normal,
                battery: 0.8 - Double(second) * 0.0005
            ))
        }
        #expect(measurements.report == """
            | What | Result |
            | --- | --- |
            | Measured for | 1 min 40 s |
            | Frames drawn a second | 58, slowest 5%: 40 |
            | Movement frames a second | 30 |
            | Network, one way | 50 ms |
            | Playback wait | 35 ms |
            | Heat, start / highest | normal / hot |
            | Battery used | 5% |
            """)
    }

    @Test("Says what it doesn't know instead of showing zero")
    func unknown() {
        var measurements = CallMeasurements()
        #expect(measurements.report == "Nothing was measured.")
        measurements.add(sample(network: nil, battery: nil))
        #expect(measurements.report.contains("| Network, one way | unknown |"))
        #expect(measurements.report.contains("| Battery used | unknown |"))
    }
}

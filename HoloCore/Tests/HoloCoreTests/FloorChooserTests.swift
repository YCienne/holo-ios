import HoloCore
import Testing

@Suite("Choosing the floor")
struct FloorChooserTests {
    private func isFloor(_ kind: Surface.Kind, at height: Float, others: [Surface] = [], camera: Float = 1.4) -> Bool {
        let surface = Surface(kind: kind, height: height)
        return FloorChooser.isFloor(surface, among: others + [surface], cameraHeight: camera)
    }

    @Test("Trusts the phone when it knows what a surface is")
    func known() {
        #expect(isFloor(.floor, at: 0))
        #expect(!isFloor(.notFloor, at: 0))
    }

    @Test("Accepts an unknown surface only when it's the lowest")
    func lowest() {
        #expect(isFloor(.unknown, at: 0))
        #expect(isFloor(.unknown, at: 0.05, others: [Surface(kind: .floor, height: 0)]))
        #expect(!isFloor(.unknown, at: 0.45, others: [Surface(kind: .unknown, height: 0)]))
        #expect(isFloor(.unknown, at: 0, others: [Surface(kind: .notFloor, height: 0.75)]))
    }

    @Test("Refuses an unknown surface too close under the phone, such as a table seen first")
    func tableSeenFirst() {
        #expect(!isFloor(.unknown, at: 0.75, camera: 1.4))
        #expect(!isFloor(.unknown, at: 0.72, camera: 1.1))
    }
}

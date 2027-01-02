import HoloCore
import Testing

@Suite("Choosing a camera format")
struct CameraFormatTests {
    private func format(_ width: Int, _ height: Int, _ speed: Int) -> CameraFormat {
        CameraFormat(width: width, height: height, framesPerSecond: speed)
    }

    @Test("Takes the slowest one that is fast enough, and then the smallest that is sharp enough")
    func lightest() {
        let formats = [
            format(1920, 1440, 60), format(1920, 1080, 60), format(3840, 2160, 30),
            format(1920, 1440, 30), format(1920, 1080, 30), format(1280, 720, 30), format(1920, 1080, 24),
        ]
        #expect(CameraFormat.lightest(of: formats) == 4)
    }

    @Test("Still saves on size when every format is fast")
    func onlyFast() {
        #expect(CameraFormat.lightest(of: [format(1920, 1440, 60), format(1920, 1080, 60)]) == 1)
    }

    @Test("Chooses nothing when nothing is good enough")
    func none() {
        #expect(CameraFormat.lightest(of: [format(1280, 720, 60)]) == nil)
        #expect(CameraFormat.lightest(of: []) == nil)
    }
}

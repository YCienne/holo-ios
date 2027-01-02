/// A picture size and speed the camera can run at.
public struct CameraFormat: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var framesPerSecond: Int

    public init(width: Int, height: Int, framesPerSecond: Int) {
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
    }

    /// The place in the list of the format that costs the least heat and still
    /// looks good enough, or nil if none does.
    ///
    /// We send 30 frames a second, so a faster camera mostly makes heat. Speed
    /// comes before size, and below 1080 lines the room looks blurry.
    public static func lightest(of formats: [CameraFormat]) -> Int? {
        formats.indices
            .filter { formats[$0].framesPerSecond >= 30 && min(formats[$0].width, formats[$0].height) >= 1080 }
            .min { formats[$0].cost < formats[$1].cost }
    }

    private var cost: (Int, Int) { (framesPerSecond, width * height) }
}

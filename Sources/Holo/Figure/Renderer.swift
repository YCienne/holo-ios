import HoloCore
import RealityKit

/// Draws the other person. The rest of the app only knows this, so that the
/// points figure can be swapped for another one later.
@MainActor
protocol Renderer: AnyObject {
    /// Add this to a scene. Its origin is on the floor, between the feet, and
    /// 1 unit is 1 metre.
    var root: Entity { get }

    /// Call once for each drawn frame.
    func show(_ pose: FigurePose)
}

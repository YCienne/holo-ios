import HoloCore
import RealityKit

/// Draws the other person. The rest of the app only knows this, so that one
/// figure can be swapped for another.
@MainActor
protocol Renderer: AnyObject {
    /// Add this to a scene. Its origin is on the floor, between the feet, and
    /// 1 unit is 1 metre.
    var root: Entity { get }

    /// Whether the figure idles, for want of new movement.
    var isIdle: Bool { get }

    /// Call once for each drawn frame, with the movement to show now, or nil
    /// when there is none. `now` is in milliseconds.
    func show(_ frame: PoseFrame?, at now: Double)
}

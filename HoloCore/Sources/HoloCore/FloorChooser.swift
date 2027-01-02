/// A flat, level surface the phone has found.
public struct Surface: Equatable, Sendable {
    public enum Kind: Sendable {
        case floor
        /// A table, a seat, or anything else known not to be the floor.
        case notFloor
        /// The phone hasn't worked it out, or can't.
        case unknown
    }

    public var kind: Kind
    /// In metres. Only differences between heights mean anything.
    public var height: Float

    public init(kind: Kind, height: Float) {
        self.kind = kind
        self.height = height
    }
}

/// Decides whether someone can stand on a surface, so that the figure never
/// ends up on a table.
public enum FloorChooser {
    /// Even someone sitting down holds the phone higher above the floor than
    /// this, and nobody holds it this high above a table.
    private static let smallestCameraHeight: Float = 0.8
    /// Two readings of the same floor can differ by this much.
    private static let tolerance: Float = 0.1

    public static func isFloor(_ surface: Surface, among all: [Surface], cameraHeight: Float) -> Bool {
        switch surface.kind {
        case .floor: return true
        case .notFloor: return false
        case .unknown:
            guard cameraHeight - surface.height >= smallestCameraHeight else { return false }
            // Anything lower means this one is raised.
            return all.allSatisfy { surface.height <= $0.height + tolerance }
        }
    }
}

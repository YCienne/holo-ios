import Foundation

/// Our own body at one moment, in the protocol's names and axes.
public enum BodyReading {
    /// From the middle of the head to the nose, when looking straight ahead.
    private static let headToNose = SIMD3<Float>(0, -0.03, 0.11)
    /// A tracker gives clear joints about 0.6 or more, and its guesses less than
    /// 0.3. The protocol hides a joint below 0.5.
    private static let clearConfidence: Float = 0.6

    /// Half the space between the ears, and from there to the tip of the nose.
    private static let headHalfWidth: Float = 0.075
    private static let headDepth: Float = 0.11

    /// - Parameters:
    ///   - positions: joints as seen from the camera, in metres, with y up.
    ///   - headCentre: the middle of the head, to work out the nose.
    ///   - confidence: how sure the tracker is that it sees each joint. Joints
    ///     without one are left out, because they would be guesses.
    ///   - head: the head's rotation, as the protocol has it.
    public static func joints(
        _ positions: [JointName: SIMD3<Float>],
        headCentre: SIMD3<Float>?,
        confidence: [JointName: Float],
        head: SIMD4<Float>
    ) -> [JointName: Joint] {
        guard let left = positions[.leftHip], let right = positions[.rightHip] else { return [:] }
        let hips = (left + right) / 2

        // The protocol's z points from the person to their camera. Working that
        // out from where the camera is, rather than trusting the tracker's own z,
        // also keeps someone at the edge of the picture facing the right way.
        let up = SIMD3<Float>(0, 1, 0)
        let towards = SIMD3(-hips.x, 0, -hips.z)
        let distance = length(towards)
        guard distance.isFinite, distance > 0.01 else { return [:] }
        let forward = towards / distance
        let side = cross(up, forward)
        func turned(_ position: SIMD3<Float>) -> SIMD3<Float> {
            let offset = position - hips
            return SIMD3((offset * side).sum(), offset.y, (offset * forward).sum())
        }

        var joints = positions.reduce(into: [JointName: Joint]()) { joints, item in
            guard item.key != .nose, let confidence = confidence[item.key] else { return }
            joints[item.key] = joint(at: turned(item.value), confidence)
        }
        if let headCentre, let confidence = confidence[.nose] {
            joints[.nose] = joint(at: turned(headCentre) + Rotation.apply(head, to: headToNose), confidence)
        }
        return joints.filter { $0.value.position.x.isFinite && $0.value.position.y.isFinite && $0.value.position.z.isFinite }
    }

    private static func joint(at position: SIMD3<Float>, _ confidence: Float) -> Joint {
        Joint(position: position, visibility: min(max(confidence / clearConfidence, 0), 1))
    }

    /// How far the head is turned to the side, from where the nose is between the
    /// ears in the picture. Nil when that can't be told.
    public static func headTurn(nose: SIMD2<Float>, leftEar: SIMD2<Float>, rightEar: SIMD2<Float>) -> SIMD4<Float>? {
        let across = leftEar - rightEar
        let width = (across * across).sum().squareRoot()
        guard width.isFinite, width > 0.001 else { return nil }
        let offset = ((nose - (leftEar + rightEar) / 2) * across).sum() / width
        return Rotation.around(SIMD3(0, 1, 0), by: atan2(offset / headDepth, width / 2 / headHalfWidth))
    }

    /// Without the knees and ankles. The hips stay, because the spine is aimed
    /// from them.
    public static func withoutLegs(_ joints: [JointName: Joint]) -> [JointName: Joint] {
        joints.filter { ![.leftKnee, .rightKnee, .leftAnkle, .rightAnkle].contains($0.key) }
    }
}

/// Whether we are close to our camera, or far from it.
public struct DistanceChooser: Sendable {
    /// Around 1 metre, with a gap so that someone standing there doesn't switch
    /// back and forth.
    private static let farFrom: Float = 1.1
    private static let nearFrom: Float = 0.9

    public private(set) var isFar = false

    public init() {}

    /// Keeps the last answer while the distance, in metres, isn't known.
    public mutating func update(distance: Float?) {
        guard let distance, distance.isFinite else { return }
        if distance >= Self.farFrom { isFar = true }
        if distance <= Self.nearFrom { isFar = false }
    }
}

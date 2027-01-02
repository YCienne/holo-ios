import Foundation

/// The value part of the way from one to the other.
func blend<Value: SIMD>(_ from: Value, _ to: Value, _ amount: Value.Scalar) -> Value
where Value.Scalar: BinaryFloatingPoint {
    from + (to - from) * amount
}

func blend<Value: BinaryFloatingPoint>(_ from: Value, _ to: Value, _ amount: Value) -> Value {
    from + (to - from) * amount
}

/// A rotation as x, y, z, w, as the protocol sends it.
///
/// Kept here because `simd` only exists on Apple's systems.
public enum Rotation {
    public static let none = SIMD4<Float>(0, 0, 0, 1)

    /// Made to length 1. Anything that isn't a rotation, such as all zeros,
    /// becomes no rotation.
    public static func normalized(_ rotation: SIMD4<Float>) -> SIMD4<Float> {
        let length = (rotation * rotation).sum().squareRoot()
        guard length.isFinite, length > 1e-6 else { return none }
        return rotation / length
    }

    /// Turns at an even speed from one rotation to the other, the short way
    /// round.
    public static func blend(_ from: SIMD4<Float>, _ to: SIMD4<Float>, _ amount: Float) -> SIMD4<Float> {
        let from = normalized(from)
        var to = normalized(to)
        var cosine = (from * to).sum()
        // A rotation and its negative are the same turn, but the way between
        // them isn't: take the near one.
        if cosine < 0 {
            to = -to
            cosine = -cosine
        }
        // Too close to divide by the sine of the angle between them.
        guard cosine < 0.9995 else { return normalized(HoloCore.blend(from, to, amount)) }
        let angle = acos(cosine)
        return normalized((from * sin((1 - amount) * angle) + to * sin(amount * angle)) / sin(angle))
    }

    /// `axis` has to be 1 long.
    public static func around(_ axis: SIMD3<Float>, by radians: Float) -> SIMD4<Float> {
        let axis = axis * sin(radians / 2)
        return SIMD4(axis.x, axis.y, axis.z, cos(radians / 2))
    }

    /// The shortest turn from one direction to another, whatever their lengths.
    public static func aim(_ from: SIMD3<Float>, at to: SIMD3<Float>) -> SIMD4<Float> {
        let lengths = length(from) * length(to)
        guard lengths.isFinite, lengths > 1e-8 else { return none }
        let cosine = (from * to).sum() / lengths
        // Exactly opposite: every sideways axis is as short, so take any.
        guard cosine > -0.999_999 else {
            let sideways = abs(from.x) > abs(from.z) ? SIMD3(-from.y, from.x, 0) : SIMD3(0, -from.z, from.y)
            return normalized(SIMD4(sideways, 0))
        }
        return normalized(SIMD4(cross(from, to) / lengths, 1 + cosine))
    }

    /// Both turns as one: `second` after `first`.
    public static func combine(_ second: SIMD4<Float>, after first: SIMD4<Float>) -> SIMD4<Float> {
        let a = second, b = first
        return SIMD4(
            a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z
        )
    }

    /// The opposite turn, for a rotation of length 1.
    public static func inverse(_ rotation: SIMD4<Float>) -> SIMD4<Float> {
        SIMD4(-rotation.x, -rotation.y, -rotation.z, rotation.w)
    }

    public static func apply(_ rotation: SIMD4<Float>, to point: SIMD3<Float>) -> SIMD3<Float> {
        let axis = SIMD3(rotation.x, rotation.y, rotation.z)
        let doubled = 2 * cross(axis, point)
        return point + rotation.w * doubled + cross(axis, doubled)
    }
}

func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

func length(_ vector: SIMD3<Float>) -> Float {
    (vector * vector).sum().squareRoot()
}

extension Joint {
    /// Below this, a joint is hidden instead of guessed at.
    public static let visibilityThreshold: Float = 0.5

    public var isVisible: Bool { visibility >= Self.visibilityThreshold }
}

extension PoseFrame {
    /// The pose part of the way to a newer frame: 0 is this one, 1 is `newer`.
    ///
    /// Anything only one of the two really measured isn't blended, as half of
    /// that would be a guess. It stays as it is here until `newer` is reached.
    public func blended(towards newer: PoseFrame, by amount: Double) -> PoseFrame {
        // Written so that an amount that isn't a number also ends here.
        guard amount > 0 else { return self }
        guard amount < 1 else { return newer }
        let share = Float(amount)

        var result = self
        for (name, newerJoint) in newer.joints {
            guard let joint = joints[name], joint.isVisible, newerJoint.isVisible else { continue }
            result.joints[name] = Joint(
                position: blend(joint.position, newerJoint.position, share),
                visibility: blend(joint.visibility, newerJoint.visibility, share)
            )
        }
        // No face scores means no face was found, and then `head` is only a
        // placeholder.
        if !face.isEmpty, !newer.face.isEmpty {
            result.head = Rotation.blend(head, newer.head, share)
            result.face = newer.face.reduce(into: [:]) { scores, score in
                scores[score.key] = blend(face[score.key] ?? score.value, score.value, share)
            }
        }
        // The newer `seq`, so that starting towards a new frame counts as
        // movement having arrived. The idle movement watches for that.
        result.seq = newer.seq
        result.time = blend(time, newer.time, amount)
        return result
    }
}

import Foundation

/// Our own face at one moment, in the protocol's names and axes.
public struct FaceReading: Equatable, Sendable {
    /// The head's rotation as seen from the camera: no rotation means looking
    /// straight at it.
    public var head: SIMD4<Float>
    /// Empty when no face was found, and then `head` means nothing.
    public var scores: [String: Float]

    public static let notFound = FaceReading(head: Rotation.none, scores: [:])

    public init(head: SIMD4<Float>, scores: [String: Float]) {
        self.head = head
        self.scores = scores
    }

    /// Turns a head's rotation in the room into its rotation as seen from the
    /// camera.
    ///
    /// The protocol's z points towards the sender's camera, and the web app
    /// measures the head from there. So someone looking at their phone looks
    /// straight at the other person, however they hold it. Up stays up: tilting
    /// the phone sideways doesn't tilt the head.
    public static func head(_ rotation: SIMD4<Float>, at head: SIMD3<Float>, seenFrom camera: SIMD3<Float>) -> SIMD4<Float> {
        let towards = camera - head
        let distance = length(towards)
        guard distance.isFinite, distance > 0.01 else { return Rotation.none }
        let turn = Rotation.around(SIMD3(0, 1, 0), by: atan2(towards.x, towards.z))
        let tilt = Rotation.around(SIMD3(1, 0, 0), by: -asin(min(max(towards.y / distance, -1), 1)))
        let facingCamera = Rotation.combine(turn, after: tilt)
        return Rotation.normalized(Rotation.combine(Rotation.inverse(facingCamera), after: Rotation.normalized(rotation)))
    }
}

/// The face scores this app sends, by the names the protocol uses.
///
/// They are the web app's 52, without `_neutral`, which ARKit doesn't have.
/// ARKit's `tongueOut` is left out because the web app doesn't know it.
public enum FaceScore: String, CaseIterable, Sendable {
    case browDownLeft, browDownRight, browInnerUp, browOuterUpLeft, browOuterUpRight
    case cheekPuff, cheekSquintLeft, cheekSquintRight
    case eyeBlinkLeft, eyeBlinkRight, eyeLookDownLeft, eyeLookDownRight, eyeLookInLeft, eyeLookInRight
    case eyeLookOutLeft, eyeLookOutRight, eyeLookUpLeft, eyeLookUpRight
    case eyeSquintLeft, eyeSquintRight, eyeWideLeft, eyeWideRight
    case jawForward, jawLeft, jawOpen, jawRight
    case mouthClose, mouthDimpleLeft, mouthDimpleRight, mouthFrownLeft, mouthFrownRight, mouthFunnel
    case mouthLeft, mouthLowerDownLeft, mouthLowerDownRight, mouthPressLeft, mouthPressRight, mouthPucker
    case mouthRight, mouthRollLower, mouthRollUpper, mouthShrugLower, mouthShrugUpper
    case mouthSmileLeft, mouthSmileRight, mouthStretchLeft, mouthStretchRight
    case mouthUpperUpLeft, mouthUpperUpRight
    case noseSneerLeft, noseSneerRight
}

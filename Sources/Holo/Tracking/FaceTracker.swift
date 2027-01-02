import ARKit
import HoloCore

/// Reads our own face from ARKit, in the protocol's names and axes.
///
/// ARKit's face has the protocol's axes already: x towards the person's own
/// left, y up, and z out of the face. Left and right scores are the person's
/// own in both as well.
enum FaceTracker {
    static func read(_ frame: ARFrame) -> FaceReading {
        guard
            let face = frame.anchors.lazy.compactMap({ $0 as? ARFaceAnchor }).first,
            face.isTracked
        else { return .notFound }

        let scores = FaceScore.allCases.reduce(into: [String: Float]()) { scores, score in
            scores[score.rawValue] = face.blendShapes[score.location]?.floatValue
        }
        let camera = frame.camera.transform.columns.3
        let head = face.transform.columns.3
        return FaceReading(
            head: FaceReading.head(
                simd_quatf(face.transform).vector,
                at: SIMD3(head.x, head.y, head.z),
                seenFrom: SIMD3(camera.x, camera.y, camera.z)
            ),
            scores: scores
        )
    }

    /// From our face to the camera in metres, or nil when no face was found.
    static func distance(in frame: ARFrame) -> Float? {
        guard
            let face = frame.anchors.lazy.compactMap({ $0 as? ARFaceAnchor }).first,
            face.isTracked
        else { return nil }
        return simd_distance(face.transform.columns.3, frame.camera.transform.columns.3)
    }
}

extension FaceScore {
    fileprivate var location: ARFaceAnchor.BlendShapeLocation {
        switch self {
        case .browDownLeft: .browDownLeft
        case .browDownRight: .browDownRight
        case .browInnerUp: .browInnerUp
        case .browOuterUpLeft: .browOuterUpLeft
        case .browOuterUpRight: .browOuterUpRight
        case .cheekPuff: .cheekPuff
        case .cheekSquintLeft: .cheekSquintLeft
        case .cheekSquintRight: .cheekSquintRight
        case .eyeBlinkLeft: .eyeBlinkLeft
        case .eyeBlinkRight: .eyeBlinkRight
        case .eyeLookDownLeft: .eyeLookDownLeft
        case .eyeLookDownRight: .eyeLookDownRight
        case .eyeLookInLeft: .eyeLookInLeft
        case .eyeLookInRight: .eyeLookInRight
        case .eyeLookOutLeft: .eyeLookOutLeft
        case .eyeLookOutRight: .eyeLookOutRight
        case .eyeLookUpLeft: .eyeLookUpLeft
        case .eyeLookUpRight: .eyeLookUpRight
        case .eyeSquintLeft: .eyeSquintLeft
        case .eyeSquintRight: .eyeSquintRight
        case .eyeWideLeft: .eyeWideLeft
        case .eyeWideRight: .eyeWideRight
        case .jawForward: .jawForward
        case .jawLeft: .jawLeft
        case .jawOpen: .jawOpen
        case .jawRight: .jawRight
        case .mouthClose: .mouthClose
        case .mouthDimpleLeft: .mouthDimpleLeft
        case .mouthDimpleRight: .mouthDimpleRight
        case .mouthFrownLeft: .mouthFrownLeft
        case .mouthFrownRight: .mouthFrownRight
        case .mouthFunnel: .mouthFunnel
        case .mouthLeft: .mouthLeft
        case .mouthLowerDownLeft: .mouthLowerDownLeft
        case .mouthLowerDownRight: .mouthLowerDownRight
        case .mouthPressLeft: .mouthPressLeft
        case .mouthPressRight: .mouthPressRight
        case .mouthPucker: .mouthPucker
        case .mouthRight: .mouthRight
        case .mouthRollLower: .mouthRollLower
        case .mouthRollUpper: .mouthRollUpper
        case .mouthShrugLower: .mouthShrugLower
        case .mouthShrugUpper: .mouthShrugUpper
        case .mouthSmileLeft: .mouthSmileLeft
        case .mouthSmileRight: .mouthSmileRight
        case .mouthStretchLeft: .mouthStretchLeft
        case .mouthStretchRight: .mouthStretchRight
        case .mouthUpperUpLeft: .mouthUpperUpLeft
        case .mouthUpperUpRight: .mouthUpperUpRight
        case .noseSneerLeft: .noseSneerLeft
        case .noseSneerRight: .noseSneerRight
        }
    }
}

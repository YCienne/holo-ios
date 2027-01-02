/// The joints a `pose` message can carry.
///
/// The raw values are the names used on the network, so they must match
/// `JOINT_NAMES` in the web app's `shared/poseFrame.ts`.
public enum JointName: String, CaseIterable, Sendable {
    case nose
    case leftShoulder
    case rightShoulder
    case leftElbow
    case rightElbow
    case leftWrist
    case rightWrist
    case leftHip
    case rightHip
    case leftKnee
    case rightKnee
    case leftAnkle
    case rightAnkle
}

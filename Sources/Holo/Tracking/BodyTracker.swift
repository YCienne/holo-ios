import ARKit
import HoloCore
import Vision
import os

/// Follows our whole body and our face with the front camera, while the iPhone
/// stands somewhere in front of us.
///
/// ARKit finds the face, and Vision finds the body in the same pictures. They
/// stay on the phone, and each one is forgotten once it has been read.
@MainActor
@Observable
final class BodyTracker: NSObject {
    typealias MovementHandler = @MainActor (
        _ time: Double, _ joints: [JointName: HoloCore.Joint], _ readFace: () -> FaceReading
    ) -> Void

    static var isSupported: Bool { ARFaceTrackingConfiguration.isSupported }

    /// Finding a body costs far more than finding a face, and heat with it.
    private static let bodyInterval = 1000.0 / 15
    /// Older than this, a body no longer says where we are now.
    private static let bodyLifetime = 400.0

    /// Whether we are in the picture, to help us find a good place.
    private(set) var seesBody = false
    /// Milliseconds from the camera seeing us to having the result.
    @ObservationIgnored private(set) var delay: Double?

    @ObservationIgnored private let session = ARSession()
    @ObservationIgnored private var onMovement: MovementHandler?
    @ObservationIgnored private var chooser = DistanceChooser()
    @ObservationIgnored private var keeper = FaceKeeper()
    @ObservationIgnored private var body: (sighting: BodySighting, time: Double)?
    @ObservationIgnored private var analysis: Task<Void, Never>?
    @ObservationIgnored private var lastAnalysis = -Double.infinity
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var loudness: Float = 0
    @ObservationIgnored private var head = Rotation.none

    /// `readLoudness` gives how loud our voice is, to move the mouth when the
    /// face is too far away to see.
    func start(
        loudness readLoudness: @escaping @MainActor () async -> Float, _ onMovement: @escaping MovementHandler
    ) {
        guard Self.isSupported, self.onMovement == nil else { return }
        self.onMovement = onMovement
        session.delegate = self
        session.run(ARFaceTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
        listening = Task {
            while !Task.isCancelled {
                if chooser.isFar { loudness = await readLoudness() }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Turns the camera off as well, and not just its results.
    func stop() {
        onMovement = nil
        session.pause()
        analysis?.cancel()
        analysis = nil
        listening?.cancel()
        listening = nil
        body = nil
        seesBody = false
        loudness = 0
        delay = nil
    }

    private func follow(_ frame: ARFrame) {
        guard let onMovement else { return }
        let time = frame.timestamp * 1000
        findBody(in: frame, at: time)

        if let body, time - body.time > Self.bodyLifetime { self.body = nil }
        if (body != nil) != seesBody { seesBody = body != nil }

        let face = FaceTracker.read(frame)
        chooser.update(distance: FaceTracker.distance(in: frame) ?? body?.sighting.distance)
        if !face.scores.isEmpty {
            head = face.head
        } else if let turn = body?.sighting.headTurn {
            head = turn
        }
        delay = ProcessInfo.processInfo.systemUptime * 1000 - time

        let joints = body?.sighting.joints(head: head) ?? [:]
        onMovement(time, chooser.isFar ? joints : BodyReading.withoutLegs(joints)) {
            keeper.face(
                face, headTurn: body?.sighting.headTurn, isFar: chooser.isFar, isBodySeen: body != nil,
                loudness: loudness, at: time
            )
        }
    }

    /// One picture at a time: starting more would only make each one later.
    private func findBody(in frame: ARFrame, at time: Double) {
        guard analysis == nil, time - lastAnalysis >= Self.bodyInterval else { return }
        lastAnalysis = time
        let picture = Picture(buffer: frame.capturedImage)
        analysis = Task {
            let sighting = await BodySighting.find(in: picture)
            guard !Task.isCancelled else { return }
            analysis = nil
            if let sighting { body = (sighting, time) }
        }
    }
}

// The session calls back on the main queue, because it has no other.
extension BodyTracker: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        follow(frame)
    }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        Logger(subsystem: "io.github.ycienne.holo", category: "tracking")
            .error("The front camera stopped: \((error as NSError).code)")
    }
}

/// ARKit never changes a picture after handing it over, so another thread can
/// read it.
private struct Picture: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

/// What Vision found in one picture.
private struct BodySighting: Sendable {
    /// From the camera, in metres.
    var positions: [JointName: SIMD3<Float>] = [:]
    var headCentre: SIMD3<Float>?
    var confidence: [JointName: Float] = [:]
    var headTurn: SIMD4<Float>?
    var distance: Float?

    func joints(head: SIMD4<Float>) -> [JointName: HoloCore.Joint] {
        BodyReading.joints(positions, headCentre: headCentre, confidence: confidence, head: head)
    }

    /// The 3D request always gives a whole body, also the parts it can't see.
    /// The 2D one says how sure it is of each part, so it takes both.
    @concurrent
    static func find(in picture: Picture) async -> BodySighting? {
        // The iPhone stands upright, and its camera's pictures lie on their side.
        let handler = ImageRequestHandler(picture.buffer, orientation: .right)
        guard
            let (bodies, outlines) = try? await handler.perform(
                DetectHumanBodyPose3DRequest(), DetectHumanBodyPoseRequest()
            ),
            let body = bodies.first,
            let outline = outlines.max(by: { $0.confidence < $1.confidence })
        else { return nil }

        var sighting = BodySighting()
        for (name, joint3D, joint2D) in names {
            if let joint3D { sighting.positions[name] = position(of: joint3D, in: body) }
            sighting.confidence[name] = outline.joint(for: joint2D)?.confidence
        }
        sighting.headCentre = position(of: .centerHead, in: body)
        sighting.distance = simd_length(position(of: .root, in: body))

        let (nose, left, right) = (outline.joint(for: .nose), outline.joint(for: .leftEar), outline.joint(for: .rightEar))
        if let nose, let left, let right, min(nose.confidence, left.confidence, right.confidence) > 0.3 {
            sighting.headTurn = BodyReading.headTurn(
                nose: point(nose), leftEar: point(left), rightEar: point(right)
            )
        }
        return sighting
    }

    private static func position(
        of joint: HumanBodyPose3DObservation.JointName, in body: HumanBodyPose3DObservation
    ) -> SIMD3<Float> {
        let place = body.cameraRelativePosition(for: joint).columns.3
        return SIMD3(place.x, place.y, place.z)
    }

    private static func point(_ joint: Vision.Joint) -> SIMD2<Float> {
        SIMD2(Float(joint.location.x), Float(joint.location.y))
    }

    /// Vision has no nose in 3D: it's worked out from the middle of the head.
    private static let names: [(
        JointName, HumanBodyPose3DObservation.JointName?, HumanBodyPoseObservation.JointName
    )] = [
        (.nose, nil, .nose),
        (.leftShoulder, .leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow, .leftElbow), (.rightElbow, .rightElbow, .rightElbow),
        (.leftWrist, .leftWrist, .leftWrist), (.rightWrist, .rightWrist, .rightWrist),
        (.leftHip, .leftHip, .leftHip), (.rightHip, .rightHip, .rightHip),
        (.leftKnee, .leftKnee, .leftKnee), (.rightKnee, .rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle, .rightAnkle),
    ]
}

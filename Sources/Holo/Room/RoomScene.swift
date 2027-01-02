import ARKit
import Combine
import HoloCore
import RealityKit

/// The camera's view of the room, with the other person standing in it.
@MainActor
@Observable
final class RoomScene: NSObject {
    enum Hint: Equatable {
        case cameraDenied
        /// This device, or its AR, can't show the room.
        case unavailable
        case lookForFloor
        case tapFloor
        case thatIsNotTheFloor
    }

    /// What the user should do next, or nil when the figure is in place.
    private(set) var hint: Hint? = .lookForFloor
    /// Whether the figure plays its idle movement, for want of new frames.
    private(set) var isIdle = true

    @ObservationIgnored let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    @ObservationIgnored private let renderer: any Renderer = PointsRenderer()
    @ObservationIgnored private var animator = FigureAnimator()
    @ObservationIgnored private var updates: (any Cancellable)?
    @ObservationIgnored private var refusal: Task<Void, Never>?
    /// Where the figure stands. ARKit keeps it in place as it learns the room.
    @ObservationIgnored private var spot: (anchor: ARAnchor, entity: AnchorEntity)?

    /// Starts the camera, and draws the pose that `movement` gives for each
    /// moment, in milliseconds.
    func start(showing movement: @escaping @MainActor (Double) -> PoseFrame?) {
        guard updates == nil else { return } // Already running.
        guard ARWorldTrackingConfiguration.isSupported else {
            hint = .unavailable
            return
        }
        // Everything the figure is drawn with is flat colour, so the costlier
        // effects would only add heat.
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableHDR, .disableCameraGrain]
        view.session.delegate = self
        view.session.run(configuration(), options: [.resetTracking, .removeExistingAnchors])

        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw(movement) }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
        refusal?.cancel()
        view.session.pause()
        if let spot {
            view.scene.removeAnchor(spot.entity)
            view.session.remove(anchor: spot.anchor)
        }
        spot = nil
    }

    private func configuration() -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = .horizontal
        return configuration
    }

    private func draw(_ movement: (Double) -> PoseFrame?) {
        let now = ProcessInfo.processInfo.systemUptime * 1000
        // Also before the figure has a place, so that it's ready when it does.
        renderer.show(animator.update(with: movement(now), at: now))
        if animator.isIdle != isIdle { isIdle = animator.isIdle }
    }

    // MARK: Placing the figure

    /// Stands the figure on the floor at a point on the screen.
    func place(at point: CGPoint) {
        guard updates != nil, hint != .cameraDenied else { return }
        // The nearest surface at that point: a tap on a table must not reach
        // through it to the floor behind.
        guard
            let hit = view.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal).first,
            let plane = hit.anchor as? ARPlaneAnchor
        else {
            if spot == nil { updateHint() }
            return
        }
        let planes = self.planes
        guard isFloor(plane, among: planes) else {
            refuse()
            return
        }

        let position = hit.worldTransform.columns.3
        let camera = view.cameraTransform.translation
        // Facing us, but upright, wherever the phone is.
        let turn = simd_quatf(angle: atan2(camera.x - position.x, camera.z - position.z), axis: SIMD3(0, 1, 0))
        var transform = simd_float4x4(turn)
        transform.columns.3 = position
        stand(at: ARAnchor(name: "figure", transform: transform))
        refusal?.cancel()
        hint = nil
    }

    private func refuse() {
        hint = .thatIsNotTheFloor
        refusal?.cancel()
        refusal = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, hint == .thatIsNotTheFloor else { return }
            hint = nil
            updateHint()
        }
    }

    private func stand(at anchor: ARAnchor) {
        let entity = AnchorEntity(anchor: anchor)
        entity.addChild(renderer.root)
        if let shadow { entity.addChild(shadow) }
        view.session.add(anchor: anchor)
        view.scene.addAnchor(entity)
        if let old = spot {
            view.scene.removeAnchor(old.entity)
            view.session.remove(anchor: old.anchor)
        }
        spot = (anchor, entity)
    }

    @ObservationIgnored private lazy var shadow = SoftShadow.make()

    private var planes: [ARPlaneAnchor] {
        view.session.currentFrame?.anchors.compactMap { $0 as? ARPlaneAnchor } ?? []
    }

    private func isFloor(_ plane: ARPlaneAnchor, among planes: [ARPlaneAnchor]) -> Bool {
        FloorChooser.isFloor(
            Surface(plane),
            among: planes.filter { $0.alignment == .horizontal }.map(Surface.init),
            cameraHeight: view.cameraTransform.translation.y
        )
    }

    private func updateHint() {
        guard spot == nil, hint != .cameraDenied, hint != .unavailable else { return }
        let planes = self.planes
        let hint: Hint = planes.contains { isFloor($0, among: planes) } ? .tapFloor : .lookForFloor
        // Don't wipe the reason a tap was refused the moment a surface changes.
        if self.hint == .thatIsNotTheFloor, hint == .tapFloor { return }
        if hint != self.hint { self.hint = hint }
    }
}

// The session calls back on the main queue, because it has no other.
extension RoomScene: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARPlaneAnchor }) { updateHint() }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARPlaneAnchor }) { updateHint() }
    }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        hint = (error as? ARError)?.code == .cameraUnauthorized ? .cameraDenied : .unavailable
    }
}

extension Surface {
    init(_ plane: ARPlaneAnchor) {
        let kind: Kind = switch plane.classification {
        case .floor: .floor
        case .none: .unknown
        default: .notFloor
        }
        self.init(kind: kind, height: (plane.transform * SIMD4(plane.center, 1)).y)
    }
}

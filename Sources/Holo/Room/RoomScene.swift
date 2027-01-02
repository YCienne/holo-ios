import ARKit
import Combine
import HoloCore
import RealityKit
import os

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

    /// Whether this iPhone can follow our face while the back camera shows the
    /// room.
    static var canTrackFace: Bool { ARWorldTrackingConfiguration.supportsUserFaceTracking }

    /// Gets the time of each camera frame in milliseconds, and a way to read our
    /// face from it, to use only when it's needed.
    typealias FaceHandler = @MainActor (_ time: Double, _ readFace: () -> FaceReading) -> Void

    /// What the user should do next, or nil when the figure is in place.
    private(set) var hint: Hint? = .lookForFloor
    /// Whether the figure plays its idle movement, for want of new frames.
    private(set) var isIdle = true

    /// Whether the realistic character is there to switch to. Without it, only
    /// the points figure is.
    private(set) var hasCharacter = false
    /// Which of the two is shown. The character, as soon as it has loaded.
    private(set) var showsCharacter = false

    /// Whether the figure stands on a plain stage instead of in the room,
    /// because the iPhone is following our whole body. It can't use both cameras
    /// that way at once.
    private(set) var isOnStage = false

    /// Counts up with each drawn frame, for measuring.
    @ObservationIgnored private(set) var framesDrawn = 0

    /// Milliseconds from the camera seeing our face to having the result, or nil
    /// while it isn't tracked.
    @ObservationIgnored private(set) var trackingDelay: Double?
    @ObservationIgnored private var isTrackingFace = false
    /// Looking for surfaces costs heat, so we only do it to place the figure.
    @ObservationIgnored private var isFindingFloor = true
    @ObservationIgnored private var findingFloorEnd: Task<Void, Never>?
    /// Whether ARKit refused the light camera format, so its own is used.
    @ObservationIgnored private var needsDefaultFormat = false
    @ObservationIgnored private var onFace: FaceHandler?

    // Made when first used: SwiftUI can create spare copies of this object, and
    // an AR view is far too heavy to make for nothing.
    @ObservationIgnored private(set) lazy var view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    @ObservationIgnored private(set) lazy var stageView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    @ObservationIgnored private var stage: AnchorEntity?
    @ObservationIgnored private var movement: (@MainActor (Double) -> PoseFrame?)?
    @ObservationIgnored private lazy var points = PointsRenderer()
    @ObservationIgnored private var character: RealisticRenderer?
    @ObservationIgnored private var loading: Task<Void, Never>?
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
        // The figures look fine without the costlier effects, which would only
        // add heat.
        view.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableHDR, .disableCameraGrain]
        view.session.delegate = self
        view.session.run(configuration(), options: [.resetTracking, .removeExistingAnchors])

        self.movement = movement
        drawWithUpdates(of: view)
        loadCharacter()
    }

    private func drawWithUpdates(of view: ARView) {
        updates?.cancel()
        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw() }
        }
    }

    // MARK: The stage

    /// Turns the back camera off and shows the figure on a plain background.
    /// 1 unit stays 1 metre, seen from a few steps away.
    func enterStage() {
        guard updates != nil, !isOnStage else { return }
        isOnStage = true
        stopTrackingFace()
        findingFloorEnd?.cancel()
        view.session.pause()

        let stage = self.stage ?? makeStage()
        self.stage = stage
        stage.addChild(renderer.root)
        drawWithUpdates(of: stageView)
    }

    /// Back to the room, where the figure stood.
    func leaveStage() {
        guard isOnStage else { return }
        isOnStage = false
        renderer.root.removeFromParent()
        spot?.entity.addChild(renderer.root)
        drawWithUpdates(of: view)
        updateConfiguration()
    }

    private func makeStage() -> AnchorEntity {
        stageView.environment.background = .color(.black)
        let stage = AnchorEntity(world: .zero)
        let camera = PerspectiveCamera()
        camera.look(at: SIMD3(0, 0.95, 0), from: SIMD3(0, 1.2, 2.6), relativeTo: nil)
        stage.addChild(camera)
        stageView.scene.addAnchor(stage)
        return stage
    }

    /// Until it's there, and if it can't be loaded, the points figure stands in.
    private func loadCharacter() {
        guard character == nil, let url = CharacterModel.url else { return }
        loading = Task {
            do {
                let character = try await RealisticRenderer(contentsOf: url)
                guard !Task.isCancelled else { return }
                self.character = character
                hasCharacter = true
                switchFigure()
            } catch {
                Logger(subsystem: "io.github.ycienne.holo", category: "figure")
                    .error("Couldn't load the character: \(error, privacy: .public)")
            }
        }
    }

    private var renderer: any Renderer {
        if showsCharacter, let character { character } else { points }
    }

    /// Changes between the character and the points figure, in the same place.
    func switchFigure() {
        guard hasCharacter else { return }
        renderer.root.removeFromParent()
        showsCharacter.toggle()
        (isOnStage ? stage : spot?.entity)?.addChild(renderer.root)
    }

    func stop() {
        updates?.cancel()
        updates = nil
        movement = nil
        isOnStage = false
        onFace = nil
        isTrackingFace = false
        trackingDelay = nil
        refusal?.cancel()
        loading?.cancel()
        findingFloorEnd?.cancel()
        isFindingFloor = true
        view.session.pause()
        if let spot {
            view.scene.removeAnchor(spot.entity)
            view.session.remove(anchor: spot.anchor)
        }
        spot = nil
    }

    /// Starts following our face with the front camera.
    func trackFace(_ onFace: @escaping FaceHandler) {
        guard Self.canTrackFace else { return }
        self.onFace = onFace
        setTrackingFace(true)
    }

    /// Turns the front camera off as well, and not just its results.
    func stopTrackingFace() {
        onFace = nil
        trackingDelay = nil
        setTrackingFace(false)
    }

    private func setTrackingFace(_ isOn: Bool) {
        guard isOn != isTrackingFace else { return }
        isTrackingFace = isOn
        updateConfiguration()
    }

    private func setFindingFloor(_ isOn: Bool) {
        findingFloorEnd?.cancel()
        guard isOn != isFindingFloor else { return }
        isFindingFloor = isOn
        updateConfiguration()
    }

    private func updateConfiguration() {
        // Without options, the room and the figure stay where they are, and so
        // do the surfaces found so far.
        if updates != nil, !isOnStage { view.session.run(configuration()) }
    }

    /// The camera's picture size and speed, to show while measuring.
    var cameraFormat: String {
        if isOnStage { return "on us" }
        guard let format = view.session.configuration?.videoFormat else { return "unknown" }
        return "\(Int(format.imageResolution.width))×\(Int(format.imageResolution.height)) at \(format.framesPerSecond)/s"
    }

    private static let lightFormat: ARConfiguration.VideoFormat? = {
        // The ultra-wide camera sees the room differently, so leave it out.
        let formats = ARWorldTrackingConfiguration.supportedVideoFormats
            .filter { $0.captureDeviceType == .builtInWideAngleCamera }
        let index = CameraFormat.lightest(of: formats.map {
            CameraFormat(
                width: Int($0.imageResolution.width),
                height: Int($0.imageResolution.height),
                framesPerSecond: $0.framesPerSecond
            )
        })
        return index.map { formats[$0] }
    }()

    private func configuration() -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = isFindingFloor ? .horizontal : []
        if !needsDefaultFormat, let format = Self.lightFormat { configuration.videoFormat = format }
        configuration.userFaceTrackingEnabled = isTrackingFace
        return configuration
    }

    private func draw() {
        let now = ProcessInfo.processInfo.systemUptime * 1000
        framesDrawn += 1
        // Also before the figure has a place, so that it's ready when it does.
        let renderer = renderer
        renderer.show(movement?(now), at: now)
        if renderer.isIdle != isIdle { isIdle = renderer.isIdle }
    }

    // MARK: Placing the figure

    /// Stands the figure on the floor at a point on the screen.
    func place(at point: CGPoint) {
        guard updates != nil, !isOnStage, hint != .cameraDenied else { return }
        // The nearest surface at that point: a tap on a table must not reach
        // through it to the floor behind.
        guard
            let hit = view.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal).first,
            let plane = hit.anchor as? ARPlaneAnchor
        else {
            if spot != nil { findFloorAgain() }
            updateHint()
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
        setFindingFloor(false)
    }

    /// Looks for more floor, to move the figure to a part we haven't seen. It
    /// gives up after a while, because the tap may have been an accident.
    private func findFloorAgain() {
        setFindingFloor(true)
        findingFloorEnd = Task {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            setFindingFloor(false)
            if hint == .lookForFloor || hint == .tapFloor { hint = nil }
        }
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
        guard isFindingFloor, hint != .cameraDenied, hint != .unavailable else { return }
        let planes = self.planes
        let hint: Hint = planes.contains { isFloor($0, among: planes) } ? .tapFloor : .lookForFloor
        // Don't wipe the reason a tap was refused the moment a surface changes.
        if self.hint == .thatIsNotTheFloor, hint == .tapFloor { return }
        if hint != self.hint { self.hint = hint }
    }
}

// The session calls back on the main queue, because it has no other.
extension RoomScene: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard isTrackingFace, let onFace else { return }
        // ARKit's clock is the phone's own, so this is also right for sending.
        let time = frame.timestamp * 1000
        trackingDelay = ProcessInfo.processInfo.systemUptime * 1000 - time
        onFace(time) { FaceTracker.read(frame) }
    }

    /// After a phone call or a locked screen, finds the same room again, so the
    /// figure stands where it stood.
    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARPlaneAnchor }) { updateHint() }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        if anchors.contains(where: { $0 is ARPlaneAnchor }) { updateHint() }
    }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        let code = (error as? ARError)?.code
        if code == .unsupportedConfiguration, !needsDefaultFormat {
            // Perhaps the light format can't be used with face tracking. A
            // warmer phone is better than no room at all.
            needsDefaultFormat = true
            updateConfiguration()
            return
        }
        hint = code == .cameraUnauthorized ? .cameraDenied : .unavailable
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

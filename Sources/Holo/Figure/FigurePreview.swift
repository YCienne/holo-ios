import Combine
import HoloCore
import RealityKit
import SwiftUI

/// Shows the figure on a plain background with made-up movement, so it can be
/// looked at without a call or the camera.
struct FigurePreview: View {
    private enum Kind: Hashable { case points, character }

    @State private var kind = Kind.points

    var body: some View {
        Group {
            if kind == .character, let url = CharacterModel.url {
                CharacterPreview(url: url)
            } else {
                PointsPreview()
            }
        }
        .toolbar {
            // Only when the app was built with a character.
            if CharacterModel.url != nil {
                Picker("Figure", selection: $kind) {
                    Text("Points").tag(Kind.points)
                    Text("Character").tag(Kind.character)
                }
                .pickerStyle(.segmented)
            }
        }
        .navigationTitle("Figure")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PointsPreview: View {
    @State private var sample = SampleMovement()

    var body: some View {
        FigureView(sample: sample)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack {
                    Toggle("Legs", isOn: $sample.hasLegs)
                    Toggle("Moving", isOn: $sample.isMoving)
                }
                .padding()
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .padding()
            }
    }
}

/// Someone who looks around, talks, blinks and waves.
@MainActor
@Observable
final class SampleMovement {
    var hasLegs = true
    var isMoving = true
    @ObservationIgnored private var last = PoseFrame.resting

    func frame(at now: Double) -> PoseFrame {
        if isMoving { last = moving(at: now) }
        guard !hasLegs else { return last }
        var frame = last
        for name in [JointName.leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle] {
            frame.joints[name] = nil
        }
        return frame
    }

    private func moving(at now: Double) -> PoseFrame {
        let seconds = now / 1000
        func wave(every period: Double) -> Float { Float(sin(seconds / period * 2 * .pi)) }

        var frame = PoseFrame.resting
        frame.seq = Int(now)
        frame.time = now
        // Looks left and right, and nods.
        frame.head = Rotation.combine(
            Rotation.around(SIMD3(0, 1, 0), by: 0.5 * wave(every: 5)),
            after: Rotation.around(SIMD3(1, 0, 0), by: 0.15 * wave(every: 3))
        )
        let isBlinking = seconds.truncatingRemainder(dividingBy: 3) < 0.15
        frame.face = [
            "jawOpen": max(0, wave(every: 0.7)) * 0.6,
            "eyeBlinkLeft": isBlinking ? 1 : 0, "eyeBlinkRight": isBlinking ? 1 : 0,
            "mouthSmileLeft": max(0, wave(every: 8)), "mouthSmileRight": max(0, wave(every: 8)),
            "browInnerUp": max(0, wave(every: 6)),
            "eyeLookOutLeft": max(0, wave(every: 4)), "eyeLookInRight": max(0, wave(every: 4)),
            "eyeLookInLeft": max(0, -wave(every: 4)), "eyeLookOutRight": max(0, -wave(every: 4)),
        ]
        frame.joints[.leftElbow]?.position = SIMD3(0.4, 0.4, 0.1)
        frame.joints[.leftWrist]?.position = SIMD3(0.45 + 0.1 * wave(every: 1.2), 0.65, 0.15)
        return frame
    }
}

private struct FigureView: UIViewRepresentable {
    let sample: SampleMovement

    @MainActor
    final class Coordinator {
        let renderer: any Renderer = PointsRenderer()
        var animator = FigureAnimator()
        var updates: (any Cancellable)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.black)

        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(context.coordinator.renderer.root)
        let camera = PerspectiveCamera()
        camera.look(at: SIMD3(0, 0.9, 0), from: SIMD3(0, 1.3, 2.6), relativeTo: nil)
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)

        let sample = sample
        context.coordinator.updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak coordinator = context.coordinator] _ in
            MainActor.assumeIsolated {
                guard let coordinator else { return }
                let now = ProcessInfo.processInfo.systemUptime * 1000
                coordinator.renderer.show(coordinator.animator.update(with: sample.frame(at: now), at: now))
            }
        }
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {}

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.updates?.cancel()
    }
}

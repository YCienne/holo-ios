import Combine
import HoloCore
import RealityKit
import SwiftUI
import os

/// Shows the realistic character on a plain background with made-up movement,
/// to check its bones and face. No call or camera needed.
struct CharacterPreview: View {
    let url: URL
    @State private var renderer: RealisticRenderer?
    @State private var problem: String?
    @State private var turn: Float = 0
    @State private var isClose = true
    @State private var sample = CharacterSample()

    var body: some View {
        CharacterView(renderer: renderer, sample: sample, turn: turn, isClose: isClose)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack {
                    Text(problem ?? renderer?.summary ?? "Loading…")
                        .font(.caption.monospacedDigit())
                    Picker("Movement", selection: $sample.movement) {
                        Text("Still").tag(CharacterSample.Movement.still)
                        Text("Talking").tag(CharacterSample.Movement.talking)
                        Text("Each shape").tag(CharacterSample.Movement.eachShape)
                    }
                    .pickerStyle(.segmented)
                    if sample.movement == .eachShape {
                        Text(sample.shape ?? "–").font(.headline)
                    }
                    LabeledContent("Turn") { Slider(value: $turn, in: -180...180) }
                    Toggle("Close-up", isOn: $isClose)
                }
                .padding()
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .padding()
            }
            .task {
                do {
                    let renderer = try await RealisticRenderer(contentsOf: url)
                    sample.shapes = renderer.shapes.sorted()
                    self.renderer = renderer
                } catch {
                    Logger(subsystem: "io.github.ycienne.holo", category: "figure")
                        .error("Couldn't load the character: \(error, privacy: .public)")
                    problem = "The character couldn't be loaded."
                }
            }
    }
}

/// What the character does in the preview.
@MainActor
@Observable
private final class CharacterSample {
    enum Movement { case still, talking, eachShape }

    var movement = Movement.talking
    /// The one being shown, when they are shown one by one.
    private(set) var shape: String?
    @ObservationIgnored var shapes: [String] = []
    @ObservationIgnored private let person = SampleMovement()

    func frame(at now: Double) -> PoseFrame? {
        switch movement {
        case .still: return nil
        case .talking: return person.frame(at: now)
        case .eachShape:
            guard !shapes.isEmpty else { return nil }
            // Each one for a second and a half, and neutral in between.
            let turns = now / 1500
            let next = shapes[Int(turns) % shapes.count]
            if next != shape { shape = next }
            var frame = PoseFrame.resting
            frame.seq = Int(now) // Always new, or the face would rest.
            frame.face = [next: turns.truncatingRemainder(dividingBy: 1) < 0.7 ? 1 : 0]
            return frame
        }
    }
}

private struct CharacterView: UIViewRepresentable {
    let renderer: RealisticRenderer?
    let sample: CharacterSample
    let turn: Float
    let isClose: Bool

    @MainActor
    final class Coordinator {
        let stand = Entity()
        let camera = PerspectiveCamera()
        var updates: (any Cancellable)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.darkGray)

        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(context.coordinator.stand)
        anchor.addChild(context.coordinator.camera)
        view.scene.addAnchor(anchor)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let coordinator = context.coordinator
        if let renderer, coordinator.updates == nil {
            coordinator.stand.addChild(renderer.root)
            let sample = sample
            coordinator.updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak renderer] _ in
                MainActor.assumeIsolated {
                    let now = ProcessInfo.processInfo.systemUptime * 1000
                    renderer?.show(sample.frame(at: now), at: now)
                }
            }
        }
        coordinator.stand.orientation = simd_quatf(angle: turn * .pi / 180, axis: SIMD3(0, 1, 0))
        // Higher than the middle of the picture, to stay clear of the controls.
        let target = isClose ? SIMD3<Float>(0, 1.52, 0) : SIMD3(0, 0.7, 0)
        coordinator.camera.look(at: target, from: target + (isClose ? SIMD3(0, 0.05, 0.9) : SIMD3(0, 0.3, 3)), relativeTo: nil)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) {
        coordinator.updates?.cancel()
    }
}

import RealityKit
import SwiftUI
import os

/// Shows the realistic character on a plain background, to check that its bones
/// and face survived the conversion. No call or camera needed.
struct CharacterPreview: View {
    let url: URL
    @State private var model: CharacterModel?
    @State private var problem: String?
    @State private var armAngle: Float = -75
    @State private var turn: Float = 0
    @State private var isBlinking = false
    @State private var isMouthOpen = false

    var body: some View {
        CharacterView(model: model, turn: turn)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                VStack {
                    Text(problem ?? model?.summary ?? "Loading…")
                        .font(.caption.monospacedDigit())
                    LabeledContent("Arm") { Slider(value: $armAngle, in: -75...75) }
                    LabeledContent("Turn") { Slider(value: $turn, in: -180...180) }
                    Toggle("Blink", isOn: $isBlinking)
                    Toggle("Open mouth", isOn: $isMouthOpen)
                }
                .padding()
                .background(.regularMaterial, in: .rect(cornerRadius: 16))
                .padding()
            }
            .task {
                do {
                    let model = try await CharacterModel(contentsOf: url)
                    self.model = model
                    model.liftLeftArm(by: armAngle * .pi / 180)
                } catch {
                    Logger(subsystem: "io.github.ycienne.holo", category: "figure")
                        .error("Couldn't load the character: \(error, privacy: .public)")
                    problem = "The character couldn't be loaded."
                }
            }
            .onChange(of: armAngle) { _, angle in model?.liftLeftArm(by: angle * .pi / 180) }
            .onChange(of: isBlinking) { _, isOn in
                model?.setFace(["eyeBlinkLeft": isOn ? 1 : 0, "eyeBlinkRight": isOn ? 1 : 0])
            }
            .onChange(of: isMouthOpen) { _, isOn in model?.setFace(["jawOpen": isOn ? 0.7 : 0]) }
    }
}

private struct CharacterView: UIViewRepresentable {
    let model: CharacterModel?
    let turn: Float

    @MainActor
    final class Coordinator {
        let stand = Entity()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        view.environment.background = .color(.darkGray)

        let anchor = AnchorEntity(world: .zero)
        anchor.addChild(context.coordinator.stand)
        let light = DirectionalLight()
        light.light.intensity = 2500
        light.look(at: .zero, from: SIMD3(1, 2, 3), relativeTo: nil)
        anchor.addChild(light)
        let camera = PerspectiveCamera()
        camera.look(at: SIMD3(0, 0.85, 0), from: SIMD3(0, 1.3, 2.6), relativeTo: nil)
        anchor.addChild(camera)
        view.scene.addAnchor(anchor)
        return view
    }

    func updateUIView(_ view: ARView, context: Context) {
        let stand = context.coordinator.stand
        if let model, model.root.parent == nil { stand.addChild(model.root) }
        stand.orientation = simd_quatf(angle: turn * .pi / 180, axis: SIMD3(0, 1, 0))
    }
}

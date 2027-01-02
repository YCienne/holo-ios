import Foundation
import HoloCore
import RealityKit

/// Draws the other person as the realistic character.
///
/// The character keeps its own size, which is a real person's. Its legs stand
/// still when the other person's can't be seen.
@MainActor
final class RealisticRenderer: Renderer {
    let root = Entity()
    var isIdle: Bool { animator.isIdle }

    /// What was really loaded, to compare with the file on the PC.
    let summary: String
    /// The names of the face shapes it has.
    let shapes: Set<String>

    private let model: CharacterModel
    private var animator: CharacterAnimator

    init(contentsOf url: URL) async throws {
        let model = try await CharacterModel(contentsOf: url)
        self.model = model
        animator = CharacterAnimator(rest: model.rest, shapes: model.shapes)
        summary = model.summary
        shapes = model.shapes
        root.addChild(model.root)

        // From the front and above. Without it, faces look flat.
        let light = DirectionalLight()
        light.light.intensity = 2000
        light.look(at: .zero, from: SIMD3(1, 2, 3), relativeTo: nil)
        root.addChild(light)
    }

    func show(_ frame: PoseFrame?, at now: Double) {
        model.show(animator.update(with: frame, at: now))
    }
}

import Foundation
import RealityKit

/// The realistic person: a skinned model whose bones and face can be moved.
@MainActor
final class CharacterModel {
    /// Where the character is, or nil when the app was built without one.
    static var url: URL? {
        Bundle.module.url(forResource: "character", withExtension: "usdz", subdirectory: "Character")
    }

    /// The feet are at its origin, and it looks along z.
    let root: Entity

    private struct Skin {
        let model: ModelEntity
        /// Each bone's transform relative to its parent, as the file has it.
        let rest: [Transform]
        let bones: [String: Int]
        let parents: [Int?]
    }

    private let skins: [Skin]
    private let faces: [Entity]

    init(contentsOf url: URL) async throws {
        root = try await Entity(contentsOf: url)

        var skins: [Skin] = []
        var faces: [Entity] = []
        for entity in Self.all(in: root) {
            if let model = entity as? ModelEntity, !model.jointNames.isEmpty {
                skins.append(Self.skin(of: model))
            }
            if let mesh = entity.components[ModelComponent.self]?.mesh {
                let shapes = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
                if shapes.weightSet.contains(where: { !$0.weightNames.isEmpty }) {
                    entity.components.set(shapes)
                    faces.append(entity)
                }
            }
        }
        self.skins = skins
        self.faces = faces
    }

    /// What was really loaded, to compare with the file on the PC.
    var summary: String {
        let bones = Set(skins.flatMap(\.bones.keys)).count
        let shapes = Set(faces.flatMap { face in
            face.components[BlendShapeWeightsComponent.self]?.weightSet.flatMap(\.weightNames) ?? []
        }).count
        let height = root.visualBounds(relativeTo: nil).extents.y
        return String(format: "%d bones · %d face shapes · %.2f m", bones, shapes, height)
    }

    /// Swings the left arm up from straight out sideways, or down if the angle
    /// is negative. In radians.
    func liftLeftArm(by angle: Float) {
        for skin in skins {
            guard
                let arm = skin.bones["LeftArm"], let forearm = skin.bones["LeftForeArm"],
                let hips = skin.bones["Hips"], let head = skin.bones["Head"]
            else { continue }
            func position(_ bone: Int) -> SIMD3<Float> {
                let column = Self.placement(of: bone, in: skin).columns.3
                return SIMD3(column.x, column.y, column.z)
            }
            // Worked out from the bones, so it's right whichever way is up in
            // the file's skeleton.
            let axis = simd_normalize(simd_cross(position(forearm) - position(arm), position(head) - position(hips)))
            let parent = skin.parents[arm].map { Transform(matrix: Self.placement(of: $0, in: skin)).rotation }
                ?? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

            var transforms = skin.model.jointTransforms
            transforms[arm].rotation = parent.inverse * simd_quatf(angle: angle, axis: axis) * parent * skin.rest[arm].rotation
            skin.model.jointTransforms = transforms
        }
    }

    /// Sets face shapes by their ARKit names, each from 0 to 1. Others stay as
    /// they are.
    func setFace(_ scores: [String: Float]) {
        for face in faces {
            guard var shapes = face.components[BlendShapeWeightsComponent.self] else { continue }
            for var data in shapes.weightSet {
                for (index, name) in data.weightNames.enumerated() {
                    guard let score = scores[Self.lastPart(of: name)] else { continue }
                    data.weights[index] = score
                }
                shapes.weightSet.set(data)
            }
            face.components.set(shapes)
        }
    }

    // MARK: Reading the file

    private static func all(in entity: Entity) -> [Entity] {
        [entity] + entity.children.flatMap { all(in: $0) }
    }

    /// Bones are named by their whole path, like "Hips/Spine/Neck".
    private static func skin(of model: ModelEntity) -> Skin {
        let paths = model.jointNames
        let places = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return Skin(
            model: model,
            rest: model.jointTransforms,
            bones: Dictionary(paths.enumerated().map { (lastPart(of: $1), $0) }, uniquingKeysWith: { first, _ in first }),
            parents: paths.map { path in
                path.lastIndex(of: "/").flatMap { places[String(path[..<$0])] }
            }
        )
    }

    private static func lastPart(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Where a bone is in the model when it's at rest.
    private static func placement(of bone: Int, in skin: Skin) -> simd_float4x4 {
        let own = skin.rest[bone].matrix
        return skin.parents[bone].map { placement(of: $0, in: skin) * own } ?? own
    }
}

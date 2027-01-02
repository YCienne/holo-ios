import Foundation
import HoloCore
import RealityKit

/// The realistic person: a skinned model whose bones and face can be moved.
@MainActor
final class CharacterModel {
    enum LoadingError: Error {
        case missingBone(String)
        case wrongSkeleton
    }

    /// Where the character is, or nil when the app was built without one.
    static var url: URL? {
        Bundle.module.url(forResource: "character", withExtension: "usdz", subdirectory: "Character")
    }

    /// The feet are at its origin, and it looks along z.
    let root: Entity
    /// Its own joints in the T-pose, as `root` sees them.
    let rest: RestPose
    /// The names of the face shapes it has.
    let shapes: Set<String>

    private let skins: [Skin]
    private let faces: [Face]
    private let boneCount: Int

    init(contentsOf url: URL) async throws {
        let root = Entity()
        root.addChild(try await Entity(contentsOf: url))
        self.root = root

        let parts = Self.all(in: root)
        let models = parts.compactMap { $0 as? ModelEntity }.filter { !$0.jointNames.isEmpty }
        let skeletons = models.map { Skeleton($0, in: root) }
        guard let fullest = skeletons.max(by: { $0.places.count < $1.places.count }) else {
            throw LoadingError.wrongSkeleton
        }
        rest = try Self.restPose(of: fullest)
        boneCount = fullest.places.count
        skins = zip(models, skeletons).map(Skin.init)
        faces = parts.compactMap(Face.init)
        shapes = Set(faces.flatMap(\.names))
    }

    /// What was really loaded, to compare with the file on the PC.
    var summary: String {
        String(
            format: "%d bones · %d face shapes · %.2f m",
            boneCount, shapes.count, root.visualBounds(relativeTo: nil).extents.y
        )
    }

    /// Call once for each drawn frame.
    func show(_ pose: CharacterPose) {
        for skin in skins { skin.show(pose) }
        for face in faces { face.show(pose.face) }
    }

    private static func all(in entity: Entity) -> [Entity] {
        [entity] + entity.children.flatMap { all(in: $0) }
    }

    private static func restPose(of skeleton: Skeleton) throws -> RestPose {
        func position(_ bone: String) throws -> SIMD3<Float> {
            guard let place = skeleton.places[bone] else { throw LoadingError.missingBone(bone) }
            return place.position
        }
        let leftEye = try position("LeftEye"), rightEye = try position("RightEye")
        // The nose isn't a bone. Measured on an Avaturn character, its tip is
        // this far below and in front of the eyes, for the space between them.
        let nose = (leftEye + rightEye) / 2 + SIMD3(0, -0.49, 0.65) * simd_distance(leftEye, rightEye)
        let rest = RestPose(joints: [
            .nose: nose,
            .leftShoulder: try position("LeftArm"), .rightShoulder: try position("RightArm"),
            .leftElbow: try position("LeftForeArm"), .rightElbow: try position("RightForeArm"),
            .leftWrist: try position("LeftHand"), .rightWrist: try position("RightHand"),
            .leftHip: try position("LeftUpLeg"), .rightHip: try position("RightUpLeg"),
            .leftKnee: try position("LeftLeg"), .rightKnee: try position("RightLeg"),
            .leftAnkle: try position("LeftFoot"), .rightAnkle: try position("RightFoot"),
        ])
        // Upright, with its left arm out to its own left. Otherwise every turn
        // would be around the wrong axis.
        guard let rest, rest.direction(of: .spine).y > 0.9, rest.direction(of: .leftUpperArm).x > 0.9 else {
            throw LoadingError.wrongSkeleton
        }
        return rest
    }
}

/// The bones of one part of the character, before anything moves them.
@MainActor
private struct Skeleton {
    struct Place {
        let index: Int
        let position: SIMD3<Float>
        /// How the bone's parent is turned, as the character's root sees it.
        let parentRotation: simd_quatf
    }

    /// By the bone's own name, such as "LeftArm".
    let places: [String: Place]

    init(_ model: ModelEntity, in root: Entity) {
        let paths = model.jointNames
        let rest = model.jointTransforms
        let indices = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        // The file's skeleton can have another side up than the character has.
        let toRoot = model.transformMatrix(relativeTo: root)

        /// Bones are named by their whole path, like "Hips/Spine/Neck".
        func parent(of index: Int) -> Int? {
            let path = paths[index]
            return path.lastIndex(of: "/").flatMap { indices[String(path[..<$0])] }
        }
        func matrix(of index: Int?) -> simd_float4x4 {
            guard let index else { return toRoot }
            return matrix(of: parent(of: index)) * rest[index].matrix
        }

        places = Dictionary(paths.indices.map { index in
            let column = matrix(of: index).columns.3
            return (lastPart(of: paths[index]), Place(
                index: index,
                position: SIMD3(column.x, column.y, column.z),
                parentRotation: Transform(matrix: matrix(of: parent(of: index))).rotation
            ))
        }, uniquingKeysWith: { first, _ in first })
    }
}

/// Turns the bones of one part of the character.
@MainActor
private struct Skin {
    private struct Turning {
        let index: Int
        let parentRotation: simd_quatf
        let turn: (CharacterPose) -> SIMD4<Float>?
    }

    private let model: ModelEntity
    private let rest: [Transform]
    private let turning: [Turning]

    init(_ model: ModelEntity, _ skeleton: Skeleton) {
        self.model = model
        rest = model.jointTransforms
        var turning = Bone.allCases.compactMap { bone in
            skeleton.places[bone.avaturnName].map { place in
                Turning(index: place.index, parentRotation: place.parentRotation) { $0.bones[bone] }
            }
        }
        if let head = skeleton.places["Head"] {
            turning.append(Turning(index: head.index, parentRotation: head.parentRotation, turn: \.head))
        }
        self.turning = turning
    }

    func show(_ pose: CharacterPose) {
        var transforms = rest
        for bone in turning {
            guard let turn = bone.turn(pose) else { continue }
            // The turn is around the character's axes, and a joint's rotation
            // around its parent's.
            transforms[bone.index].rotation = bone.parentRotation.inverse * simd_quatf(vector: turn)
                * bone.parentRotation * rest[bone.index].rotation
        }
        model.jointTransforms = transforms
    }
}

/// One part of the character with face shapes, such as the eyelashes.
@MainActor
private final class Face {
    private let entity: Entity
    /// For each set of weights, the shape each weight is for.
    private let order: [[String]]
    private var shown: [String: Float] = [:]

    var names: [String] { order.flatMap { $0 } }

    /// Nil when this part has no face shapes.
    init?(_ entity: Entity) {
        guard let mesh = entity.components[ModelComponent.self]?.mesh else { return nil }
        let shapes = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: mesh))
        order = shapes.weightSet.map { $0.weightNames.map(lastPart) }
        self.entity = entity
        guard order.contains(where: { !$0.isEmpty }) else { return nil }
        entity.components.set(shapes)
    }

    func show(_ scores: [String: Float]) {
        // Most parts only have some of the shapes, and often none has changed.
        let hasChanged = order.contains { names in
            names.contains { abs((scores[$0] ?? 0) - (shown[$0] ?? 0)) > 0.001 }
        }
        guard hasChanged, var shapes = entity.components[BlendShapeWeightsComponent.self] else { return }
        for (var data, names) in zip(Array(shapes.weightSet), order) {
            for (index, name) in names.enumerated() { data.weights[index] = scores[name] ?? 0 }
            shapes.weightSet.set(data)
        }
        entity.components.set(shapes)
        shown = scores
    }
}

private func lastPart(of path: String) -> String {
    path.split(separator: "/").last.map(String.init) ?? path
}

extension Bone {
    /// Avaturn names its bones as Mixamo does.
    fileprivate var avaturnName: String {
        switch self {
        case .spine: "Spine"
        case .neck: "Neck"
        case .leftUpperArm: "LeftArm"
        case .leftLowerArm: "LeftForeArm"
        case .rightUpperArm: "RightArm"
        case .rightLowerArm: "RightForeArm"
        case .leftUpperLeg: "LeftUpLeg"
        case .leftLowerLeg: "LeftLeg"
        case .rightUpperLeg: "RightUpLeg"
        case .rightLowerLeg: "RightLeg"
        }
    }
}

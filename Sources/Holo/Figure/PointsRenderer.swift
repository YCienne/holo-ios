import HoloCore
import RealityKit
import UIKit

/// Draws dots for the joints, lines for the limbs, and a simple head.
@MainActor
final class PointsRenderer: Renderer {
    let root = Entity()
    var isIdle: Bool { animator.isIdle }

    private var animator = FigureAnimator()
    private let dots: [Part]
    private let limbs: [Part]
    private let head = Head()

    init() {
        let dotMesh = MeshResource.generateSphere(radius: 0.022)
        // One metre long, and stretched to fit between two joints.
        let limbMesh = MeshResource.generateBox(size: SIMD3(0.014, 1, 0.014))
        let dotPaint = Paint(.white)
        let limbPaint = Paint(UIColor(red: 0.35, green: 0.8, blue: 1, alpha: 1))

        dots = (0..<FigurePose.dotCount).map { _ in Part(dotMesh, dotPaint) }
        limbs = (0..<FigurePose.limbCount).map { _ in Part(limbMesh, limbPaint) }
        for part in dots + limbs { root.addChild(part.entity) }
        root.addChild(head.entity)
    }

    func show(_ frame: PoseFrame?, at now: Double) {
        let pose = animator.update(with: frame, at: now)
        for (part, dot) in zip(dots, pose.dots) {
            part.opacity = dot.opacity
            part.entity.position = dot.position
        }
        for (part, limb) in zip(limbs, pose.limbs) { place(part, along: limb) }
        head.show(pose.head)
    }

    private func place(_ part: Part, along limb: FigurePose.Limb) {
        // A line looks the same from both ends. Always turning it from "up" to
        // something upwards avoids a half turn, which has no single answer.
        let (bottom, top) = limb.start.y < limb.end.y ? (limb.start, limb.end) : (limb.end, limb.start)
        let length = simd_distance(bottom, top)
        guard length > 0.001 else {
            part.opacity = 0
            return
        }
        part.opacity = limb.opacity
        part.entity.position = (bottom + top) / 2
        part.entity.orientation = simd_quatf(from: SIMD3(0, 1, 0), to: (top - bottom) / length)
        part.entity.scale = SIMD3(1, length, 1)
    }
}

/// One colour at every opacity. A new material for each part in each frame
/// would be wasteful, so they are made once and shared.
@MainActor
private final class Paint {
    private static let steps: Float = 20
    private let color: UIColor
    private var materials: [Int: UnlitMaterial] = [:]

    init(_ color: UIColor) {
        self.color = color
    }

    static func step(for opacity: Float) -> Int {
        Int((min(max(opacity, 0), 1) * steps).rounded())
    }

    func material(step: Int) -> UnlitMaterial {
        if let material = materials[step] { return material }
        var material = UnlitMaterial(color: color)
        let opacity = Float(step) / Self.steps
        if opacity < 1 { material.blending = .transparent(opacity: .init(floatLiteral: opacity)) }
        materials[step] = material
        return material
    }
}

/// One drawn object that can fade. iOS 17 has no opacity for a whole entity, so
/// this changes its material, and only when the difference can be seen.
@MainActor
private final class Part {
    let entity: ModelEntity
    private let paint: Paint
    private var step = 0

    init(_ mesh: MeshResource, _ paint: Paint) {
        entity = ModelEntity(mesh: mesh, materials: [paint.material(step: 0)])
        entity.isEnabled = false
        self.paint = paint
    }

    var opacity: Float = 0 {
        didSet {
            let step = Paint.step(for: opacity)
            guard step != self.step else { return }
            self.step = step
            entity.isEnabled = step > 0
            entity.model?.materials = [paint.material(step: step)]
        }
    }
}

/// An egg-shaped head with eyes and a mouth. Sizes are in metres, and the face
/// looks along z, with the person's own left at positive x.
@MainActor
private final class Head {
    let entity = Entity()

    private static let size = SIMD3<Float>(0.078, 0.11, 0.095)
    private static let eyeHeight: Float = 0.015
    private static let eyeOffset: Float = 0.032
    private static let mouthHeight: Float = -0.05

    private let skull: Part
    private let eyes: [Part]
    private let pupils: [Part]
    private let mouth: Part
    private let corners: [Part]

    init() {
        // Every piece is this ball, stretched.
        let ball = MeshResource.generateSphere(radius: 1)
        let light = Paint(UIColor(red: 0.35, green: 0.8, blue: 1, alpha: 1))
        let white = Paint(.white)
        let dark = Paint(UIColor(red: 0.03, green: 0.1, blue: 0.2, alpha: 1))

        skull = Part(ball, light)
        eyes = [Part(ball, white), Part(ball, white)]
        pupils = [Part(ball, dark), Part(ball, dark)]
        mouth = Part(ball, dark)
        corners = [Part(ball, dark), Part(ball, dark)]

        skull.entity.scale = Self.size
        for part in allParts { entity.addChild(part.entity) }
    }

    private var allParts: [Part] { [skull] + eyes + pupils + [mouth] + corners }

    func show(_ head: FigurePose.Head) {
        entity.position = head.position
        entity.orientation = simd_quatf(vector: head.rotation)
        for part in allParts { part.opacity = head.opacity }

        let face = head.face
        showEye(0, side: 1, open: face.leftEyeOpen, gaze: face.gaze)
        showEye(1, side: -1, open: face.rightEyeOpen, gaze: face.gaze)
        showMouth(face)
    }

    private func showEye(_ index: Int, side: Float, open: Float, gaze: SIMD2<Float>) {
        // Never quite flat, so that a closed eye is a thin line.
        let height = 0.0015 + 0.0115 * open
        eyes[index].entity.position = Self.onFace(side * Self.eyeOffset, Self.eyeHeight)
        eyes[index].entity.scale = SIMD3(0.016, height, 0.005)
        pupils[index].entity.position = Self.onFace(
            side * Self.eyeOffset + gaze.x * 0.007, Self.eyeHeight + gaze.y * 0.004, lift: 0.004
        )
        pupils[index].entity.scale = SIMD3(0.006, min(0.006, height), 0.003)
    }

    private func showMouth(_ face: FaceShape) {
        let halfWidth = 0.022 + 0.008 * max(face.smile, 0) - 0.011 * face.pucker
        let halfHeight = 0.0025 + 0.02 * face.mouthOpen + 0.004 * face.pucker
        mouth.entity.position = Self.onFace(0, Self.mouthHeight)
        mouth.entity.scale = SIMD3(halfWidth, halfHeight, 0.005)
        // The corners go up in a smile and down in a frown.
        for (part, side) in zip(corners, [Float(1), -1]) {
            part.entity.position = Self.onFace(side * (halfWidth + 0.002), Self.mouthHeight + 0.01 * face.smile)
            part.entity.scale = SIMD3(0.005, 0.0035, 0.004)
        }
    }

    /// The point on the front of the head at x and y.
    private static func onFace(_ x: Float, _ y: Float, lift: Float = 0) -> SIMD3<Float> {
        let across = x / size.x, up = y / size.y
        return SIMD3(x, y, size.z * max(0, 1 - across * across - up * up).squareRoot() + lift)
    }
}

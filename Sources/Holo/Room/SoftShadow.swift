import RealityKit
import UIKit

/// A dark patch with soft edges under the figure. Without it, the figure seems
/// to float.
@MainActor
enum SoftShadow {
    private static let width: Float = 0.9

    /// Returns nil if the picture can't be made. The figure works without it.
    static func make() -> ModelEntity? {
        guard
            let image = picture(),
            let texture = try? TextureResource.generate(from: image, withName: nil, options: .init(semantic: .color))
        else { return nil }
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: 1.0)

        let shadow = ModelEntity(mesh: .generatePlane(width: width, depth: width), materials: [material])
        // Just above the floor, so the two don't flicker through each other.
        shadow.position.y = 0.003
        return shadow
    }

    private static func picture() -> CGImage? {
        let size = CGSize(width: 256, height: 256)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let colors = [0.5, 0.25, 0].map { UIColor.black.withAlphaComponent($0).cgColor } as CFArray
            guard let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]
            ) else { return }
            context.cgContext.drawRadialGradient(
                gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: size.width / 2, options: []
            )
        }.cgImage
    }
}

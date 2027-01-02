/// Turns the pose to show now into a figure standing on the floor: smoothed, at
/// real height, with joints fading in and out instead of popping.
public struct FigureAnimator: Sendable {
    /// How quickly joints fade in and out, per second.
    private static let fadeRate: Float = 10
    /// Slower than movement, so the whole figure doesn't shake with each ankle.
    private static let heightRate: Float = 8

    // Average body proportions (Drillis and Contini), as shares of someone's
    // height: hips 0.530, shoulders 0.818, ankles 0.039.
    private static let hipHeightPerTorso: Float = 0.530 / (0.818 - 0.530)
    private static let ankleHeight: Float = 0.07
    private static let averageHipHeight: Float = 0.9
    private static let believableHipHeights: ClosedRange<Float> = 0.75...1.1

    /// From the nose to the middle of the head, when looking straight ahead.
    private static let noseToHead = SIMD3<Float>(0, 0.03, -0.11)
    private static let shouldersToHead = SIMD3<Float>(0, 0.25, 0.03)
    private static let hipsToHead = SIMD3<Float>(0, 0.72, 0.03)
    /// From the middle of the head to the top of the neck.
    private static let headToNeck = SIMD3<Float>(0, -0.11, -0.02)

    private struct Point {
        var position: SIMD3<Float>
        var opacity: Float
    }

    private var points: [JointName: Point] = [:]
    private var head = FigurePose.Head()
    private var hipHeight: Float?
    /// The last hip height that came from seeing their feet.
    private var measuredHipHeight: Float?
    /// 1 when the legs are drawn, and 0 when the figure ends at the waist.
    private var legs: Float = 0

    private var lastFrame: PoseFrame?
    private var lastNewFrame: Double?
    private var lastUpdate: Double?
    private var idleSeconds: Float = 0

    public init() {}

    /// Whether the figure is idling because no new movement has arrived.
    public private(set) var isIdle = false

    /// Call once for each drawn frame. `now` is in milliseconds.
    public mutating func update(with frame: PoseFrame?, at now: Double) -> FigurePose {
        // Capped, so that drawing again after a pause doesn't jump.
        let seconds = Float(min(max(now - (lastUpdate ?? now), 0), 250) / 1000)
        lastUpdate = now

        if let frame {
            if frame.seq != lastFrame?.seq { lastNewFrame = now }
            lastFrame = frame
        }
        isIdle = lastNewFrame.map { now - $0 >= IdleMovement.timeout } ?? true

        let isFirst = points.isEmpty && head.opacity == 0
        // Hold their last pose, also while a new connection replaces a lost one.
        // Before they have ever moved, stand still.
        follow(frame ?? lastFrame ?? .resting, seconds: isFirst ? .infinity : seconds)

        idleSeconds = isIdle ? idleSeconds + seconds : 0
        return pose(leaning: isIdle ? IdleMovement.lean(after: idleSeconds) : Rotation.none)
    }

    private mutating func follow(_ frame: PoseFrame, seconds: Float) {
        let moveShare = Smoothing.share(rate: Smoothing.movementRate, seconds: seconds)
        let fadeShare = Smoothing.share(rate: Self.fadeRate, seconds: seconds)
        let visible = frame.joints.filter { $0.value.isVisible }.mapValues(\.position)

        for name in JointName.allCases {
            if let position = visible[name] {
                // A joint that comes back starts where it is now, and doesn't
                // fly in from where it was last seen.
                let old = points[name].flatMap { $0.opacity > 0.05 ? $0 : nil }
                points[name] = Point(
                    position: old.map { blend($0.position, position, moveShare) } ?? position,
                    opacity: blend(old?.opacity ?? 0, 1, fadeShare)
                )
            } else if let old = points[name] {
                points[name]?.opacity = blend(old.opacity, 0, fadeShare)
            }
        }

        let hasLegs = visible[.leftAnkle] != nil || visible[.rightAnkle] != nil
        legs = blend(legs, hasLegs ? 1 : 0, fadeShare)
        followHeight(visible, seconds: seconds)
        followHead(frame, visible, moveShare: moveShare, fadeShare: fadeShare)
    }

    /// Positions are measured from the hips, so the height of the hips is what
    /// puts the feet on the floor.
    private mutating func followHeight(_ visible: [JointName: SIMD3<Float>], seconds: Float) {
        let target: Float
        let ankles = [visible[.leftAnkle], visible[.rightAnkle]].compactMap { $0?.y }
        if let lowest = ankles.min() {
            target = max(0, Self.ankleHeight - lowest)
            measuredHipHeight = target
        } else if let measuredHipHeight {
            target = measuredHipHeight
        } else if let left = visible[.leftShoulder], let right = visible[.rightShoulder] {
            let guess = length((left + right) / 2) * Self.hipHeightPerTorso
            target = min(max(guess, Self.believableHipHeights.lowerBound), Self.believableHipHeights.upperBound)
        } else {
            target = hipHeight ?? Self.averageHipHeight
        }
        hipHeight = blend(hipHeight ?? target, target, Smoothing.share(rate: Self.heightRate, seconds: seconds))
    }

    private mutating func followHead(
        _ frame: PoseFrame, _ visible: [JointName: SIMD3<Float>], moveShare: Float, fadeShare: Float
    ) {
        // Without a face, `head` isn't a measurement: ease back to neutral.
        let hasFace = !frame.face.isEmpty
        let rotation = hasFace && !isIdle ? Rotation.normalized(frame.head) : Rotation.none
        let face = isIdle ? FaceShape.neutral : FaceShape(scores: frame.face)

        let position: SIMD3<Float>?
        if let nose = visible[.nose] {
            position = nose + Rotation.apply(rotation, to: Self.noseToHead)
        } else if let left = visible[.leftShoulder], let right = visible[.rightShoulder] {
            position = (left + right) / 2 + Self.shouldersToHead
        } else {
            // A phone that only tracks its owner's face sends no joints.
            position = hasFace ? Self.hipsToHead : nil
        }

        if let position {
            let isNew = head.opacity <= 0.05
            head.position = isNew ? position : blend(head.position, position, moveShare)
        }
        head.opacity = blend(head.opacity, position == nil ? 0 : 1, fadeShare)
        head.rotation = Rotation.blend(head.rotation, rotation, moveShare)
        head.face = head.face.moved(towards: face, by: moveShare)
    }

    // MARK: Placing it on the floor

    private func pose(leaning lean: SIMD4<Float>) -> FigurePose {
        let hipHeight = SIMD3(0, self.hipHeight ?? Self.averageHipHeight, 0)
        // Only what is above the hips breathes: the feet stay where they are.
        func place(_ position: SIMD3<Float>) -> SIMD3<Float> {
            (position.y > 0 ? Rotation.apply(lean, to: position) : position) + hipHeight
        }
        func point(_ name: JointName) -> Point? {
            guard var point = points[name] else { return nil }
            point.position = place(point.position)
            if Skeleton.hips.contains(name) || Skeleton.legs.contains(name) { point.opacity *= legs }
            return point
        }

        var limbs = Skeleton.lines.map { start, end in
            guard let start = point(start), let end = point(end) else { return FigurePose.Limb() }
            return FigurePose.Limb(
                start: start.position, end: end.position, opacity: min(start.opacity, end.opacity)
            )
        }
        for side in Skeleton.sides { limbs += torso(side, place: place) }

        var head = head
        head.position = place(head.position)
        head.rotation = Rotation.combine(lean, after: head.rotation)
        limbs.append(neck(to: head, left: point(.leftShoulder), right: point(.rightShoulder)))

        return FigurePose(
            dots: Skeleton.dots.map { name in
                point(name).map { FigurePose.Dot(position: $0.position, opacity: $0.opacity) } ?? FigurePose.Dot()
            },
            limbs: limbs,
            head: head
        )
    }

    /// One side of the torso, in pieces so that it can fade out downwards.
    private func torso(
        _ side: (shoulder: JointName, hip: JointName), place: (SIMD3<Float>) -> SIMD3<Float>
    ) -> [FigurePose.Limb] {
        let pieces = Skeleton.torsoFade
        guard let shoulder = points[side.shoulder] else { return pieces.map { _ in FigurePose.Limb() } }
        // Someone at a desk often has hidden hips. The protocol measures from
        // the hips, so we still know where the torso goes, and it has faded out
        // by the time it gets there.
        let underShoulder = SIMD3(shoulder.position.x * 0.6, 0, 0)
        let hip = points[side.hip].map { blend(underShoulder, $0.position, $0.opacity) } ?? underShoulder
        let hipOpacity = points[side.hip]?.opacity ?? 0

        return pieces.enumerated().map { index, faded in
            let top = Float(index) / Float(pieces.count)
            let bottom = Float(index + 1) / Float(pieces.count)
            return FigurePose.Limb(
                start: place(blend(shoulder.position, hip, top)),
                end: place(blend(shoulder.position, hip, bottom)),
                opacity: shoulder.opacity * blend(faded, 1, min(legs, hipOpacity))
            )
        }
    }

    private func neck(to head: FigurePose.Head, left: Point?, right: Point?) -> FigurePose.Limb {
        guard let left, let right else { return FigurePose.Limb() }
        return FigurePose.Limb(
            start: (left.position + right.position) / 2,
            end: head.position + Rotation.apply(head.rotation, to: Self.headToNeck),
            opacity: min(left.opacity, right.opacity, head.opacity)
        )
    }
}

extension PoseFrame {
    /// Someone of average height, standing still and looking ahead. Shown until
    /// the first real frame.
    public static let resting = PoseFrame(
        seq: -1,
        time: 0,
        head: Rotation.none,
        face: [:],
        joints: [
            .nose: (0, 0.66, 0.14),
            .leftShoulder: (0.18, 0.49, 0), .rightShoulder: (-0.18, 0.49, 0),
            .leftElbow: (0.23, 0.21, -0.02), .rightElbow: (-0.23, 0.21, -0.02),
            .leftWrist: (0.24, -0.03, 0.06), .rightWrist: (-0.24, -0.03, 0.06),
            .leftHip: (0.1, 0, 0), .rightHip: (-0.1, 0, 0),
            .leftKnee: (0.1, -0.41, 0.02), .rightKnee: (-0.1, -0.41, 0.02),
            .leftAnkle: (0.1, -0.83, -0.02), .rightAnkle: (-0.1, -0.83, -0.02),
        ].mapValues { Joint(position: SIMD3($0.0, $0.1, $0.2), visibility: 1) }
    )
}

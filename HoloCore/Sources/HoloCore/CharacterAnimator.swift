/// How to draw a realistic figure at one moment.
public struct CharacterPose: Equatable, Sendable {
    /// Each bone's turn from the T-pose, relative to its parent's turn.
    public var bones: [Bone: SIMD4<Float>]
    /// The head's turn, relative to the neck's.
    public var head: SIMD4<Float>
    /// Every face shape the figure has, from 0 to 1.
    public var face: [String: Float]
}

/// Moves a realistic figure's body, head and face smoothly.
public struct CharacterAnimator: Sendable {
    /// Trackers rarely score a closed eye higher than about 0.8, and eyes that
    /// never quite close look odd.
    private static let closedEyeScore: Float = 0.8
    private static let blinks: Set<String> = ["eyeBlinkLeft", "eyeBlinkRight"]

    private var clock = MovementClock()
    private var body: BodyAnimator
    private var hasStarted = false
    private var head = Rotation.none
    private var face: [String: Float]

    /// `shapes` are the face shapes the figure has. Scores for any others are
    /// ignored, so a sender can't make this grow.
    public init(rest: RestPose, shapes: Set<String>) {
        body = BodyAnimator(rest: rest)
        face = Dictionary(uniqueKeysWithValues: shapes.map { ($0, 0) })
    }

    /// Whether the figure is idling because no new movement has arrived.
    public var isIdle: Bool { clock.isIdle }

    /// Call once for each drawn frame. `now` is in milliseconds.
    public mutating func update(with frame: PoseFrame?, at now: Double) -> CharacterPose {
        let elapsed = clock.advance(to: now, with: frame)
        // The character can load in the middle of a call. Start in the pose they
        // are in, instead of moving there from the T-pose's arms and face.
        let seconds = hasStarted ? elapsed : .infinity
        hasStarted = true
        let share = Smoothing.share(rate: Smoothing.movementRate, seconds: seconds)
        var bones = body.update(with: clock.lastFrame?.joints ?? [:], seconds: seconds)

        // Without scores no face was found, and then `head` isn't a measurement
        // either: ease both back to neutral. The same while idling, because a
        // face frozen halfway through a word looks broken.
        let scores = isIdle ? [:] : clock.lastFrame?.face ?? [:]
        var headTarget = Rotation.none
        if let frame = clock.lastFrame, !scores.isEmpty {
            // `head` is how the head is turned in the room, and the neck has
            // turned it already.
            let neck = Rotation.combine(bones[.spine] ?? Rotation.none, after: bones[.neck] ?? Rotation.none)
            headTarget = Rotation.combine(Rotation.inverse(neck), after: Rotation.normalized(frame.head))
        }
        head = Rotation.blend(head, headTarget, share)
        for (name, current) in face {
            face[name] = blend(current, Self.target(for: name, in: scores), share)
        }
        if let spine = bones[.spine] { bones[.spine] = Rotation.combine(clock.lean, after: spine) }
        return CharacterPose(bones: bones, head: head, face: face)
    }

    private static func target(for name: String, in scores: [String: Float]) -> Float {
        let score = (scores[name] ?? 0) / (blinks.contains(name) ? closedEyeScore : 1)
        return min(max(score, 0), 1)
    }
}

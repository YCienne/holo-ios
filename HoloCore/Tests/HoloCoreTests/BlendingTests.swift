import Foundation
import HoloCore
import Testing

@Suite("Blending two frames")
struct BlendingTests {
    private static func joint(_ x: Float, visibility: Float = 1) -> Joint {
        Joint(position: SIMD3(x, 0, 0), visibility: visibility)
    }

    private static let quarterTurn = Rotation.around(SIMD3(0, 1, 0), by: .pi / 2)

    private let older = PoseFrame(seq: 1, time: 100, head: Rotation.none, face: ["jawOpen": 0], joints: [.nose: joint(0)])
    private let newer = PoseFrame(seq: 2, time: 200, head: quarterTurn, face: ["jawOpen": 1], joints: [.nose: joint(1)])

    private func isClose(_ a: Float?, _ b: Float) -> Bool {
        a.map { abs($0 - b) < 1e-4 } ?? false
    }

    // MARK: Carried over from the web app's interpolatePoseFrames.test.ts

    @Test("Blends joints, head and face")
    func blendsAll() {
        let blended = older.blended(towards: newer, by: 0.25)
        #expect(isClose(blended.joints[.nose]?.position.x, 0.25))
        #expect(isClose(blended.face["jawOpen"], 0.25))
        #expect(isClose(blended.head.y, sin(.pi / 16))) // A quarter of 90 degrees.
        #expect(blended.time == 125)
        #expect(blended.seq == 2)
    }

    @Test("Gives the frames themselves at either end")
    func ends() {
        #expect(older.blended(towards: newer, by: 0) == older)
        #expect(older.blended(towards: newer, by: 1) == newer)
        #expect(older.blended(towards: newer, by: .nan) == older)
    }

    @Test("Doesn't blend a joint that is hidden or missing in either frame")
    func hiddenJoints() {
        var older = older, newer = newer
        older.joints = [.nose: Self.joint(0, visibility: 0.2), .leftWrist: Self.joint(0), .leftElbow: Self.joint(0)]
        newer.joints = [.nose: Self.joint(1), .leftWrist: Self.joint(1, visibility: 0.2), .rightWrist: Self.joint(1)]
        #expect(older.blended(towards: newer, by: 0.9).joints == older.joints)
    }

    @Test("Doesn't blend the head or face when either frame has no face")
    func missingFace() {
        var withoutFace = newer
        withoutFace.face = [:]
        let lost = older.blended(towards: withoutFace, by: 0.5)
        #expect(lost.head == older.head)
        #expect(lost.face == older.face)

        withoutFace = older
        withoutFace.face = [:]
        let found = withoutFace.blended(towards: newer, by: 0.5)
        #expect(found.head == older.head)
        #expect(found.face.isEmpty)
    }

    // MARK: Rotations, which the web app gets from three.js

    @Test("Turns the short way round")
    func shortWay() {
        // The same quarter turn, written the other way.
        let half = Rotation.blend(Rotation.none, -Self.quarterTurn, 0.5)
        // Both signs reversed would be the same turn, so compare them together.
        #expect(isClose(half.y * (half.w < 0 ? -1 : 1), sin(.pi / 8)))
        #expect(isClose(abs(half.w), cos(.pi / 8)))
    }

    @Test("Treats something that isn't a rotation as no rotation")
    func notARotation() {
        #expect(Rotation.normalized(SIMD4(0, 0, 0, 0)) == Rotation.none)
        #expect(Rotation.normalized(SIMD4(.infinity, 0, 0, 0)) == Rotation.none)
        #expect(Rotation.blend(SIMD4(0, 0, 0, 0), SIMD4(0, 0, 0, 0), 0.5) == Rotation.none)
    }

    @Test("Turns a point, and combines and undoes turns")
    func turnsPoints() {
        let turned = Rotation.apply(Self.quarterTurn, to: SIMD3(0, 0, 1))
        #expect(isClose(turned.x, 1))
        #expect(isClose(turned.z, 0))
        let halfTurn = Rotation.combine(Self.quarterTurn, after: Self.quarterTurn)
        #expect(isClose(Rotation.apply(halfTurn, to: SIMD3(0, 0, 1)).z, -1))
        let undone = Rotation.combine(Rotation.inverse(Self.quarterTurn), after: Self.quarterTurn)
        #expect(isClose(undone.w, 1))
    }
}

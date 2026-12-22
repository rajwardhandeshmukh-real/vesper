import Testing
import Foundation
import SceneKit
@testable import BloomCore

/// The dragons must glide: no jumps, no sudden twists, through beats and bursts alike.
@Suite struct SmoothnessTests {
    @Test func dragonsGlideThroughBeatsAndDrops() {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Smooth Operator"), palette: Palette.fallback(seed: 4))
        let dt: Float = 1 / 60
        for _ in 0..<240 { b.frame(dt: dt) }
        var heads: [[SIMD3<Float>]] = Array(repeating: [], count: 3)
        var mids: [[SIMD3<Float>]] = Array(repeating: [], count: 3)
        var fwds: [[SIMD3<Float>]] = Array(repeating: [], count: 3)
        for f in 0..<(60 * 30) {
            if f % 30 == 0 { b.beat(strength: 0.9) }
            if f == 600 || f == 1300 { b.drop() }
            b.frame(dt: dt)
            for (i, d) in b.dragons.enumerated() {
                heads[i].append(d.headWorld); mids[i].append(d.bodyWorld(30)); fwds[i].append(d.headForward)
            }
        }
        func worstAccel(_ p: [SIMD3<Float>]) -> Float {
            var w: Float = 0
            for i in 1..<(p.count - 1) { w = max(w, simd_length(p[i + 1] - 2 * p[i] + p[i - 1]) / (dt * dt)) }
            return w
        }
        func worstTurn(_ v: [SIMD3<Float>]) -> Float {
            var w: Float = 0
            for i in 1..<v.count { w = max(w, acos(min(1, simd_dot(v[i], v[i - 1])))) }
            return w * 180 / .pi
        }
        for i in 0..<3 {
            #expect(worstAccel(heads[i]) < 6, "dragon \(i) head jerks: \(worstAccel(heads[i])) u/s²")
            #expect(worstAccel(mids[i]) < 8, "dragon \(i) body jerks: \(worstAccel(mids[i])) u/s²")
            #expect(worstTurn(fwds[i]) < 2.5, "dragon \(i) head snaps \(worstTurn(fwds[i]))° in one frame")
        }
    }

    /// The flower turns the other way round from the dragons.
    @Test func flowerTurnsAgainstTheDragons() {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Counter"), palette: Palette.fallback(seed: 2))
        for _ in 0..<240 { b.frame(dt: 1 / 60) }
        let f = b.flower!
        let centre = f.simdConvertPosition(.zero, to: nil)
        func angle(_ p: SIMD3<Float>) -> Float { atan2(p.z - centre.z, p.x - centre.x) }
        let mark0 = f.headPivot.simdConvertPosition(SIMD3(0.3, 0, 0), to: nil)
        let d0 = b.dragons[0].headWorld
        for _ in 0..<60 { b.frame(dt: 1 / 60) }
        let mark1 = f.headPivot.simdConvertPosition(SIMD3(0.3, 0, 0), to: nil)
        let d1 = b.dragons[0].headWorld
        func turn(_ a: Float, _ b: Float) -> Float { var x = b - a; while x > .pi { x -= 2 * .pi }; while x < -.pi { x += 2 * .pi }; return x }
        let flowerTurn = turn(angle(mark0), angle(mark1)), dragonTurn = turn(angle(d0), angle(d1))
        #expect(abs(flowerTurn) > 0.1, "the flower should visibly turn: \(flowerTurn) rad/s")
        #expect(flowerTurn * dragonTurn < 0, "flower \(flowerTurn), dragons \(dragonTurn)")
    }
}

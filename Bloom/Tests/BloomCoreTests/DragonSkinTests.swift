import Testing
import Foundation
import SceneKit
@testable import BloomCore

/// The dragon moves as one: nothing on it twitches, and its words stay where they are on its skin.
@Suite struct DragonSkinTests {
    func scene(_ title: String = "Smooth Operator") -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: title), palette: Palette.fallback(seed: 4))
        for _ in 0..<400 { b.frame(dt: 1 / 60) }
        return b
    }

    func floats(_ s: SCNGeometrySource) -> [Float] {
        s.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    /// No part turns by jerks, even where the body climbs steeply: from one frame to the next its turning
    /// changes by a fraction of a degree. (It reached 2.4° when each part took its own bearings.)
    @Test func noPartOfTheBodyTwitches() {
        let b = scene()
        let parts = Array(stride(from: 0, to: DragonNode.segmentCount, by: 7)) + [DragonNode.segmentCount - 1]
        var last: [[simd_quatf]] = [], turn: [[SIMD3<Float>]] = []
        var worst: Float = 0, at = ""
        for f in 0..<(60 * 25) {
            if f % 30 == 0 { b.beat(strength: 0.9) }
            if f == 700 { b.drop() }
            b.frame(dt: 1 / 60)
            let now = b.dragons.map { d in parts.map { d.webParts.segments[$0].simdOrientation } + [d.webParts.head.simdOrientation] }
            if !last.isEmpty {
                var turns: [[SIMD3<Float>]] = []
                for (di, qs) in now.enumerated() {
                    turns.append(qs.enumerated().map { k, q in
                        var r = q * last[di][k].inverse
                        if r.real < 0 { r = simd_quatf(vector: -r.vector) }
                        return r.imag * (2 * 180 / .pi)
                    })
                }
                if !turn.isEmpty {
                    for di in turns.indices { for k in turns[di].indices {
                        let jerk = simd_length(turns[di][k] - turn[di][k])
                        if jerk > worst { worst = jerk; at = "dragon \(di) part \(k) frame \(f)" }
                    } }
                }
                turn = turns
            }
            last = now
        }
        #expect(worst < 0.6, "\(worst)° (\(at))")
    }

    /// The words are part of the skin: they never slide along it.
    @Test func theWordsStayPutOnTheSkin() throws {
        let b = scene()
        func words() throws -> [Float] {
            let g = try #require(b.dragons[0].webParts.body.geometry)
            return floats(try #require(g.sources(for: .texcoord).first))
        }
        let before = try words()
        for _ in 0..<90 { b.frame(dt: 1 / 60) }
        #expect(try words() == before)
    }

    /// A row of words is about as tall on the thin tail as on the chest, never squashed to a flicker.
    @Test func theWordsKeepTheirSizeDownTheTail() {
        for x in stride(from: Float(0), through: 0.97, by: 0.01) {
            let h = 2 * .pi * DragonNode.radius(x) / Float(DragonSkin.rows(at: x))
            #expect(h > 0.6 * DragonNode.lineHeight && h < 1.5 * DragonNode.lineHeight, "row height \(h) at \(x)")
        }
    }

    /// The spikes and legs sit on the skin: each segment is in the middle of its own ring of it, and the
    /// ring's top is the way the segment's spike points.
    @Test func theSkinAndTheSpikesTurnTogether() throws {
        let b = scene()
        for _ in 0..<40 {
            for _ in 0..<15 { b.frame(dt: 1 / 60) }
            for d in b.dragons {
                let p = d.webParts
                let pos = floats(try #require(p.body.geometry?.sources(for: .vertex).first))
                for i in stride(from: 3, to: DragonNode.segmentCount - 3, by: 6) {
                    let first = DragonSkin.firstVertex(ofSegment: i)
                    func point(_ k: Int) -> SIMD3<Float> { SIMD3(pos[(first + k) * 3], pos[(first + k) * 3 + 1], pos[(first + k) * 3 + 2]) }
                    let top = point(0), mid = (top + point(DragonSkin.sides / 2)) / 2
                    let seg = p.segments[i]
                    #expect(simd_distance(mid, seg.simdPosition) < 0.002)
                    let up = simd_normalize(seg.simdConvertVector(SIMD3(0, 1, 0), to: nil))
                    #expect(simd_dot(simd_normalize(top - mid), up) > 0.999)
                }
            }
        }
    }
}

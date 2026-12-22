import Testing
import Foundation
import SceneKit
@testable import BloomCore

@Suite struct DragonOrbitTests {
    /// For several very different flowers, no part of any dragon's body ever comes inside the flower.
    @Test(arguments: [FlowerKind.rose, .dahlia, .lily, .cosmos, .peony])
    func dragonsNeverPassThroughTheFlower(_ kind: FlowerKind) {
        let b = BloomScene()
        b.playsIntro = false
        var g = FlowerGenome.from(title: "Orbit \(kind.rawValue)")
        g.forcedKind = kind
        b.show(genome: g, palette: Palette.fallback(seed: 3))
        for _ in 0..<90 { b.frame(dt: 1 / 30) }                      // grown, dragons settled
        let f = b.flower!
        let sc = b.holder.simdScale.x, base = b.holder.simdPosition
        var closest: Float = .infinity
        var worst = -1
        for _ in 0..<(30 * 20) {
            b.frame(dt: 1 / 30)
            for d in b.dragons {
                for (i, p) in d.bodyPositions.enumerated() {
                    let yL = (p.y - base.y) / sc
                    let reach = f.profile.at(yL) * sc
                    let axis = simd_length(SIMD2(p.x - base.x, p.z - base.z))
                    if axis - reach < closest { closest = axis - reach; worst = i }
                }
            }
        }
        // Parts: 0…63 the spine, 64 the head, 65 the snout, 66… the wing tips.
        #expect(closest > 0.12, "a dragon came within \(closest) of the \(kind.rawValue) (part \(worst))")
    }
}

@Suite struct LyricMotionTests {
    let lines = LRC.timed([
        LyricLine(time: 10, text: "first line here", end: nil,
                  words: [LyricWord(text: "first", time: 10), LyricWord(text: "line", time: 10.4),
                          LyricWord(text: "here", time: 10.8, end: 11.2)]),
        LyricLine(time: 20, text: "second", end: nil, words: [LyricWord(text: "second", time: 20, end: 21)]),
    ])

    @Test func lineSlidesInBeforeItIsSungAndFadesAfter() {
        #expect(LyricStage.stages(at: 9, in: lines).isEmpty)
        let entering = LyricStage.stages(at: 9.8, in: lines)
        #expect(entering.count == 1 && entering[0].enter > 0 && entering[0].enter < 1)
        let sung = LyricStage.stages(at: 10.5, in: lines)
        #expect(sung.first?.enter == 1 && sung.first?.exit == 0)
        // Said by 11.2: gone well before the next line, leaving the screen clear in the gap.
        #expect(LyricStage.stages(at: 13, in: lines).isEmpty)
        #expect(LyricStage.stages(at: 19.9, in: lines).first?.index == 1)
    }

    @Test func backToBackLinesCrossOver() {
        let tight = LRC.timed([
            LyricLine(time: 10, text: "a b", end: nil, words: [LyricWord(text: "a", time: 10), LyricWord(text: "b", time: 10.5)]),
            LyricLine(time: 11.2, text: "c", end: nil, words: [LyricWord(text: "c", time: 11.2)]),
        ])
        let both = LyricStage.stages(at: 11.0, in: tight)
        #expect(both.map(\.index) == [0, 1])                         // one leaving while the next arrives
    }
}

import Testing
import Foundation
import SceneKit
@testable import BloomCore

@Suite struct PetalScheduleTests {
    @Test func petalsSpreadOverTheWholeSong() {
        for (n, length) in [(12, 200.0), (30, 240.0), (5, 95.0), (40, 60.0)] {
            let times = (0..<n).map { BloomScene.petalTime($0, of: n, length: length) }
            #expect(times.first! > 5, "the first petal waits for the song to get going")
            #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 }, "one after another")
            // The last one leaves one fall before the end, so it is gone just as the song ends.
            #expect(abs(times.last! + BloomScene.petalFall - length) < 0.6 * BloomScene.petalFall + 0.01)
            #expect(times.last! + BloomScene.petalFall <= length + 0.01)
        }
    }

    /// A whole (sped-up) song: no petals before the first is due, every one gone by the end, the
    /// fade really fading, and nothing vanishing while still bright.
    @Test func petalsFallThroughTheSongAndFadeAway() {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Petal By Petal"), palette: Palette.fallback(seed: 9))
        for _ in 0..<(60 * 6) { b.frame(dt: 1 / 60) }
        let length = 70.0
        b.setSongClock(position: 0, playing: true, duration: length)
        let f = b.flower!
        let n = f.petals.count
        #expect(n > 3)
        var popped = 0
        var lastFallen = 0
        var seen: [ObjectIdentifier: Float] = [:]
        for frame in 0..<Int(60 * (length + 1)) {
            b.frame(dt: 1 / 60)
            let t = Double(frame) / 60
            let fallen = f.petals.filter(\.shed).count
            if t < BloomScene.petalTime(0, of: n, length: length) - 0.1 { #expect(fallen == 0) }
            #expect(fallen >= lastFallen)
            lastFallen = fallen
            // A falling petal may only leave the scene once it has faded right out.
            var now: [ObjectIdentifier: Float] = [:]
            for c in b.fallLayerForTests.childNodes {
                let m = c.childNodes(passingTest: { n, _ in n.geometry != nil }).first?.geometry?.materials.first
                    ?? c.geometry?.materials.first
                now[ObjectIdentifier(c)] = (m?.value(forKey: "fade") as? NSNumber)?.floatValue ?? 1
            }
            for (id, fade) in seen where now[id] == nil && fade > 0.05 { popped += 1 }
            seen = now
        }
        let allDown = f.petals.allSatisfy { $0.shed }
        #expect(allDown, "all petals have fallen by the end")
        #expect(b.fallLayerForTests.childNodes.isEmpty, "and every one has sunk away")
        #expect(popped == 0, "\(popped) petals vanished while still visible")
    }

    @Test func seekingBackGrowsAFreshSet() {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Again"), palette: Palette.fallback(seed: 5))
        for _ in 0..<(60 * 6) { b.frame(dt: 1 / 60) }
        b.setSongClock(position: 150, playing: true, duration: 180)
        for _ in 0..<(60 * 30) { b.frame(dt: 1 / 60) }
        let f = b.flower!
        #expect(f.petals.filter(\.shed).count > 2)
        b.setSongClock(position: 0, playing: true, duration: 180)
        for _ in 0..<5 { b.frame(dt: 1 / 60) }
        let fresh = f.petals.allSatisfy { !$0.shed }
        #expect(fresh)
    }
}

@Suite struct RideViewTests {
    @Test func riddenDragonFadesAndTheBloomIsFramed() {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Hold On"), palette: Palette.fallback(seed: 1))
        for _ in 0..<240 { b.frame(dt: 1 / 60) }
        b.ride(dragon: 1)
        var sizes: [Float] = []
        for i in 0..<(60 * 12) {
            b.frame(dt: 1 / 60)
            if i > 120 {
                let fr = b.rideFrame
                #expect(fr.amount > 0.99)
                #expect(simd_length(fr.centre) < 0.08, "the bloom stays in the middle: \(fr.centre)")
                sizes.append(fr.radius)
            }
        }
        #expect(b.dragons[1].fade < 0.001)
        #expect(b.dragons[0].fade == 1 && b.dragons[2].fade == 1)
        #expect(sizes.min()! > 0.5 && sizes.max()! < 0.95, "bloom size \(sizes.min()!)…\(sizes.max()!)")
        b.resetView()
        for _ in 0..<(60 * 3) { b.frame(dt: 1 / 60) }
        #expect(b.dragons[1].fade == 1)
        #expect(b.rideFrame.amount == 0)
    }
}

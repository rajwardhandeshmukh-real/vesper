import Testing
import Foundation
import SceneKit
@testable import BloomCore

/// The fire at the end of a song: previewing it never uses up the real one, the next song never
/// inherits it, spent flames are cleared away, and a quick skip still grows the new song's flower.
@Suite struct EndingFireTests {
    func scene(length: Double) -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Last Light"), palette: Palette.fallback(seed: 4))
        for _ in 0..<120 { b.frame(dt: 1 / 60) }
        b.setRhythm(Rhythm.steady(bpm: 110, duration: length))
        b.setSongClock(position: 0, playing: true, duration: length)
        b.frame(dt: 1 / 60)
        return b
    }
    func play(_ b: BloomScene, _ seconds: Double) { for _ in 0..<Int(seconds * 60) { b.frame(dt: 1 / 60) } }
    func burning(_ b: BloomScene) -> Int { b.flames.reduce(0) { $0 + ($1.particleSystems?.count ?? 0) } }

    @Test func previewingTheEndingKeepsTheRealOne() {
        let b = scene(length: 40)
        play(b, 2)
        b.playFinale()                          // the menu's "preview the ending"
        play(b, 5)
        #expect(b.firesBreathed == 4)
        play(b, 40)                             // then the song really ends
        #expect(b.firesBreathed == 8)
    }

    @Test func theNextSongDoesNotInheritTheFire() {
        let b = scene(length: 40)
        play(b, 40 - BloomScene.finaleLead + 0.2)    // the first dragon has just breathed
        #expect(b.firesBreathed == 1)
        b.show(genome: FlowerGenome.from(title: "Next Song"), palette: Palette.fallback(seed: 5))
        b.setSongClock(position: 0, playing: true, duration: 200)
        play(b, 5)
        #expect(b.firesBreathed == 1, "the new song's dragons never breathe the old song's fire")
    }

    @Test func spentFlamesAreClearedAway() {
        let b = scene(length: 40)
        play(b, 2)
        b.playFinale()
        play(b, 1.5)
        #expect(burning(b) > 0)
        play(b, 8)
        #expect(burning(b) == 0, "no finished fire left on the fire nodes")
    }

    @Test func aQuickSkipStillGrowsTheNewFlower() throws {
        let b = scene(length: 200)
        let old = try #require(b.flower)
        // The next song, then its artwork's colours straight after, before the first build is done.
        b.showAsync(genome: FlowerGenome.from(title: "Skipped To"), palette: Palette.fallback(seed: 6), regrow: true)
        b.showAsync(genome: FlowerGenome.from(title: "Skipped To"), palette: Palette.fallback(seed: 7), regrow: false)
        var waited = 0
        while b.flower === old && waited < 600 { Thread.sleep(forTimeInterval: 0.005); b.frame(dt: 1 / 60); waited += 1 }
        let new = try #require(b.flower)
        #expect(new !== old)
        #expect(new.simdScale.x < old.simdScale.x * 0.3, "the new song's flower grows in rather than taking the old one's place")
    }

    @Test func theZoomIsKnownAfterTheFrame() {
        let b = scene(length: 120)
        #expect(!b.isZoomed)
        b.zoom(by: 3, at: SIMD2(0.2, 0.1), aspect: 1.6)
        b.frame(dt: 1 / 60)
        #expect(b.isZoomed)
        b.resetView()
        play(b, 4)
        #expect(!b.isZoomed)
    }
}

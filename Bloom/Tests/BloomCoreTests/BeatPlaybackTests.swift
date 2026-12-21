import Testing
import Foundation
@testable import BloomCore

/// The scene plays the song's rhythm against the song's clock: beats on time, nothing when paused,
/// no burst after a jump, the big moments once each, and the fire only as the song ends.
@Suite struct BeatPlaybackTests {
    func scene(length: Double, bpm: Double = 120) -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Keep Time"), palette: Palette.fallback(seed: 3))
        for _ in 0..<120 { b.tick(dt: 1 / 60) }
        var r = Rhythm.steady(bpm: bpm, duration: length)
        r.drops = [12, 40]
        b.setRhythm(r)
        b.setSongClock(position: 0, playing: true, duration: length)
        b.tick(dt: 1 / 60)
        return b
    }

    @Test func beatsKeepTime() {
        let b = scene(length: 120)
        let start = b.beatsPlayed
        for _ in 0..<(60 * 10) { b.tick(dt: 1 / 60) }              // ten seconds at 120 a minute
        #expect(abs(b.beatsPlayed - start - 20) <= 1, "\(b.beatsPlayed - start)")
        #expect(b.dropsPlayed == 0)
        for _ in 0..<(60 * 3) { b.tick(dt: 1 / 60) }                // past the big moment at 12 s
        #expect(b.dropsPlayed == 1)
    }

    @Test func aPausedSongHasNoBeats() {
        let b = scene(length: 120)
        for _ in 0..<60 { b.tick(dt: 1 / 60) }
        b.setSongClock(position: 1, playing: false, duration: 120)
        b.tick(dt: 1 / 60)
        let held = b.beatsPlayed
        for _ in 0..<(60 * 5) { b.tick(dt: 1 / 60) }
        #expect(b.beatsPlayed == held)
    }

    @Test func seekingAheadIsNotABurstOfBeats() {
        let b = scene(length: 120)
        for _ in 0..<60 { b.tick(dt: 1 / 60) }
        let before = b.beatsPlayed, drops = b.dropsPlayed
        b.setSongClock(position: 50, playing: true, duration: 120)   // past a hundred beats and two big moments
        b.tick(dt: 1 / 60)
        b.tick(dt: 1 / 60)
        #expect(b.beatsPlayed - before <= 1)
        #expect(b.dropsPlayed == drops)
        let after = b.beatsPlayed
        for _ in 0..<(60 * 2) { b.tick(dt: 1 / 60) }
        #expect(abs(b.beatsPlayed - after - 4) <= 1)                // and then on time again
    }

    @Test func fireOnlyAsTheSongEnds() {
        let length = 40.0
        let b = scene(length: length)
        var frame = 0
        while Double(frame) / 60 < length - BloomScene.finaleLead - 0.1 {
            b.tick(dt: 1 / 60); frame += 1
        }
        #expect(b.firesBreathed == 0, "no fire during the song")
        #expect(b.beatsPlayed > 60)
        for _ in 0..<(60 * 5) { b.tick(dt: 1 / 60) }
        #expect(b.firesBreathed == 4, "each dragon in turn, then all three together")
        for _ in 0..<(60 * 5) { b.tick(dt: 1 / 60) }
        #expect(b.firesBreathed == 4, "once")
    }

    @Test func noFireWhenSkippingIntoTheEnd() {
        let b = scene(length: 60)
        b.setSongClock(position: 57, playing: true, duration: 60)
        for _ in 0..<(60 * 6) { b.tick(dt: 1 / 60) }
        #expect(b.firesBreathed == 0)
    }

    @Test func playingTheSongAgainFiresAgain() {
        let b = scene(length: 30)
        for _ in 0..<(60 * 30) { b.tick(dt: 1 / 60) }
        #expect(b.firesBreathed == 4)
        b.setSongClock(position: 0, playing: true, duration: 30)    // repeat one
        for _ in 0..<(60 * 30) { b.tick(dt: 1 / 60) }
        #expect(b.firesBreathed == 8)
    }
}

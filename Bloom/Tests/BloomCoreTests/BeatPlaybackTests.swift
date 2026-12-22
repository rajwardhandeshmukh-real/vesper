import Testing
import Foundation
@testable import BloomCore

/// The scene plays the song's rhythm against the song's clock: beats on time, the glow brightest on
/// each beat, nothing when paused, no rush of beats after a jump, the burst only in the song's last
/// second, and the fire only as the song ends.
@Suite struct BeatPlaybackTests {
    func scene(length: Double, bpm: Double = 120, sure: Float? = nil) -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Keep Time"), palette: Palette.fallback(seed: 3))
        for _ in 0..<120 { b.frame(dt: 1 / 60) }
        var r = Rhythm.steady(bpm: bpm, duration: length)
        r.drops = [12, 40]                      // big moments a rhythm may still carry: never a burst
        if let sure { r.sure = sure }
        b.setRhythm(r)
        b.setSongClock(position: 0, playing: true, duration: length)
        b.frame(dt: 1 / 60)
        return b
    }

    @Test func beatsKeepTime() {
        let b = scene(length: 120)
        let start = b.beatsPlayed
        for _ in 0..<(60 * 10) { b.frame(dt: 1 / 60) }              // ten seconds at 120 a minute
        #expect(abs(b.beatsPlayed - start - 20) <= 1, "\(b.beatsPlayed - start)")
    }

    /// The glow is at its brightest on the beat itself, not a few frames after it, whether the beats
    /// are sure (a quick swell) or a guess (a soft one).
    @Test func theGlowPeaksOnTheBeat() {
        for sure in [Float(0.2), 0.6, 1] {
            let b = scene(length: 120, sure: sure)
            var trace: [(at: Double, glow: Float)] = []
            for _ in 0..<(60 * 8) { b.frame(dt: 1 / 60); trace.append(b.glowForTests) }
            var peaks: [Double] = []
            for i in 1..<(trace.count - 1)
            where trace[i].glow > trace[i - 1].glow && trace[i].glow >= trace[i + 1].glow && trace[i].glow > 0.25 {
                peaks.append(trace[i].at)
            }
            #expect(peaks.count >= 15, "a peak for every beat: \(peaks.count)")
            // Beats every half second from 0.
            let worst = peaks.map { abs($0 / 0.5 - ($0 / 0.5).rounded()) * 0.5 }.max() ?? 1
            #expect(worst < 0.025, "sure \(sure): a peak \(Int(worst * 1000)) ms off the beat")
        }
    }

    /// Even the softest beat lights the flower up enough to see, and a strong one still more.
    @Test func everyBeatCanBeSeen() {
        func brightest(_ strength: Float) -> Float {
            let b = BloomScene()
            b.playsIntro = false
            b.show(genome: FlowerGenome.from(title: "Keep Time"), palette: Palette.fallback(seed: 3))
            for _ in 0..<60 { b.frame(dt: 1 / 60) }
            b.beat(strength: strength)
            return (0..<30).map { _ in b.frame(dt: 1 / 60); return b.glowForTests.glow }.max()!
        }
        let soft = brightest(0), strong = brightest(1)
        #expect(soft > 0.25 && strong > soft * 1.8, "soft \(soft), strong \(strong)")
        #expect(BloomScene.kick(1) == 1 && BloomScene.kick(5) == 1 && BloomScene.kick(-1) == BloomScene.softestBeat)
    }

    /// The burst (the biggest glow, with light sweeping up, a ripple and the dragons' surge) comes
    /// once, in the last second of the song, and nowhere else.
    @Test func theBurstComesOnlyInTheLastSecond() {
        let length = 40.0
        let b = scene(length: length)
        var frame = 1
        while Double(frame) / 60 < length - 1.1 { b.frame(dt: 1 / 60); frame += 1 }
        #expect(b.burstsPlayed == 0, "no burst during the song")
        for _ in 0..<12 { b.frame(dt: 1 / 60) }                     // into the last second
        #expect(b.burstsPlayed == 1)
        for _ in 0..<(60 * 4) { b.frame(dt: 1 / 60) }
        #expect(b.burstsPlayed == 1, "once")
        #expect(b.firesBreathed == 4, "the dragons still breathe fire as the song ends")
    }

    @Test func noBurstWhenSkippingIntoTheLastSecond() {
        let b = scene(length: 60)
        b.setSongClock(position: 59.5, playing: true, duration: 60)
        for _ in 0..<(60 * 2) { b.frame(dt: 1 / 60) }
        #expect(b.burstsPlayed == 0)
    }

    @Test func theBurstComesAgainWhenTheSongDoes() {
        let b = scene(length: 30)
        for _ in 0..<(60 * 30) { b.frame(dt: 1 / 60) }
        #expect(b.burstsPlayed == 1)
        b.setSongClock(position: 0, playing: true, duration: 30)    // repeat one
        for _ in 0..<(60 * 30) { b.frame(dt: 1 / 60) }
        #expect(b.burstsPlayed == 2)
    }

    @Test func aPausedSongHasNoBeats() {
        let b = scene(length: 120)
        for _ in 0..<60 { b.frame(dt: 1 / 60) }
        b.setSongClock(position: 1, playing: false, duration: 120)
        b.frame(dt: 1 / 60)
        let held = b.beatsPlayed
        for _ in 0..<(60 * 5) { b.frame(dt: 1 / 60) }
        #expect(b.beatsPlayed == held)
    }

    @Test func seekingAheadIsNotABurstOfBeats() {
        let b = scene(length: 120)
        for _ in 0..<60 { b.frame(dt: 1 / 60) }
        let before = b.beatsPlayed
        b.setSongClock(position: 50, playing: true, duration: 120)   // past a hundred beats
        b.frame(dt: 1 / 60)
        b.frame(dt: 1 / 60)
        #expect(b.beatsPlayed - before <= 1)
        #expect(b.burstsPlayed == 0)
        let after = b.beatsPlayed
        for _ in 0..<(60 * 2) { b.frame(dt: 1 / 60) }
        #expect(abs(b.beatsPlayed - after - 4) <= 1)                // and then on time again
    }

    @Test func fireOnlyAsTheSongEnds() {
        let length = 40.0
        let b = scene(length: length)
        var frame = 0
        while Double(frame) / 60 < length - BloomScene.finaleLead - 0.1 {
            b.frame(dt: 1 / 60); frame += 1
        }
        #expect(b.firesBreathed == 0, "no fire during the song")
        #expect(b.beatsPlayed > 60)
        for _ in 0..<(60 * 5) { b.frame(dt: 1 / 60) }
        #expect(b.firesBreathed == 4, "each dragon in turn, then all three together")
        for _ in 0..<(60 * 5) { b.frame(dt: 1 / 60) }
        #expect(b.firesBreathed == 4, "once")
    }

    @Test func noFireWhenSkippingIntoTheEnd() {
        let b = scene(length: 60)
        b.setSongClock(position: 57, playing: true, duration: 60)
        for _ in 0..<(60 * 6) { b.frame(dt: 1 / 60) }
        #expect(b.firesBreathed == 0)
    }

    @Test func playingTheSongAgainFiresAgain() {
        let b = scene(length: 30)
        for _ in 0..<(60 * 30) { b.frame(dt: 1 / 60) }
        #expect(b.firesBreathed == 4)
        b.setSongClock(position: 0, playing: true, duration: 30)    // repeat one
        for _ in 0..<(60 * 30) { b.frame(dt: 1 / 60) }
        #expect(b.firesBreathed == 8)
    }
}

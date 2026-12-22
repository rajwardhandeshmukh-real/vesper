import Testing
import Foundation
@testable import BloomCore

/// A made-up band: kick, snare, hi-hats, a bass line and a soft chord, `seconds` long.
private func band(bpm: Double, seconds: Double, sr: Double = 44_100, start: Double = 0.13) -> [Float] {
    let n = Int(seconds * sr)
    var out = [Float](repeating: 0, count: n)
    var rng = SplitMix64(seed: UInt64(bpm * 100))
    let beat = 60 / bpm
    for i in 0..<n {
        let t = Double(i) / sr
        let x = t - start
        var s = 0.0
        if x >= 0 {
            let inBeat = x.truncatingRemainder(dividingBy: beat)
            let k = Int(x / beat)
            let inHalf = x.truncatingRemainder(dividingBy: beat / 2)
            if k % 2 == 0 { s += 0.9 * sin(2 * .pi * 52 * inBeat) * exp(-inBeat * 16) }        // kick on 1 and 3
            if k % 2 == 1 { s += 0.45 * (Double(rng.unit()) * 2 - 1) * exp(-inBeat * 22) }  // snare on 2 and 4
            s += 0.12 * (Double(rng.unit()) * 2 - 1) * exp(-inHalf * 60)                    // hats on the eighths
            let note = [55.0, 55, 65.4, 49][(k / 4) % 4]
            s += 0.25 * sin(2 * .pi * note * t) * (0.6 + 0.4 * exp(-inBeat * 4))           // bass
        }
        s += 0.05 * (sin(2 * .pi * 220 * t) + sin(2 * .pi * 277.2 * t) + sin(2 * .pi * 329.6 * t))   // a pad
        out[i] = Float(s * 0.5)
    }
    return out
}

/// Lyrics sung on a grid: each line starts on the first beat of a bar, a word on every beat.
private func sung(bpm: Double, phase: Double, seconds: Double, barsPerLine: Int = 2,
                  text: (Int) -> String = { "line number \($0) of the song" }) -> [LyricLine] {
    let p = 60 / bpm
    var lines: [LyricLine] = []
    var rng = SplitMix64(seed: 7)
    var bar = 4
    var i = 0
    while Double(bar * 4) * p + phase < seconds - 8 {
        let start = phase + Double(bar * 4) * p
        let words = (0..<(barsPerLine * 4 - 2)).map { k -> LyricWord in
            let jitter = Double(rng.unit()) * 0.03 - 0.015
            let t = start + Double(k) * p + jitter
            return LyricWord(text: "w\(k)", time: t, end: t + p * 0.7)
        }
        lines.append(LyricLine(time: start, text: text(i), end: words.last!.end, words: words))
        bar += barsPerLine
        i += 1
    }
    return lines
}

/// A bar of music repeated: each hit is (beat within the bar, what): 0 kick, 1 snare, 2 hat, 3 a soft
/// chord (slow attack, long ring), 4 a soft snare tap, 5 a sharp piano or horn stab. A little timing
/// noise, like a real player. `cycle` is how many beats go round before the pattern repeats.
private func groove(bpm: Double, seconds: Double, hits: [(Double, Int)], sr: Double = 22_050,
                    cycle: Double = 4) -> [Float] {
    let n = Int(seconds * sr)
    var out = [Float](repeating: 0, count: n)
    var rng = SplitMix64(seed: UInt64(bpm * 7))
    let beat = 60 / bpm
    var bar = 0.0
    while bar * cycle * beat < seconds {
        for (pos, kind) in hits {
            let t0 = (bar * cycle + pos) * beat + 0.2 + Double(rng.unit() - 0.5) * 0.012
            let i0 = Int(t0 * sr)
            let len = Int((kind == 3 ? 1.2 : 0.25) * sr)
            for i in 0..<len where i0 + i < n && i0 + i >= 0 {
                let t = Double(i) / sr
                var v = 0.0
                switch kind {
                case 0: v = 0.9 * sin(2 * .pi * (48 + 60 * exp(-t * 30)) * t) * exp(-t * 14)
                case 1: v = 0.5 * (Double(rng.unit()) * 2 - 1) * exp(-t * 20) + 0.2 * sin(2 * .pi * 190 * t) * exp(-t * 25)
                case 2: v = 0.1 * (Double(rng.unit()) * 2 - 1) * exp(-t * 70)
                case 4: v = 0.25 * (Double(rng.unit()) * 2 - 1) * exp(-t * 35)
                case 5:
                    let env = min(t / 0.005, 1) * exp(-t * 6)
                    v = 0.35 * env * (sin(2 * .pi * 233 * t) + sin(2 * .pi * 277 * t) + sin(2 * .pi * 349 * t) + sin(2 * .pi * 466 * t))
                default:
                    let env = min(t / 0.04, 1) * exp(-t * 2.2)
                    v = 0.18 * env * (sin(2 * .pi * 261.6 * t) + sin(2 * .pi * 329.6 * t) + sin(2 * .pi * 392 * t))
                }
                out[i0 + i] += Float(v)
            }
        }
        bar += 1
    }
    return out
}

/// A marching snare: kick on 1 and 3, snare on 2 and 4, soft taps on every other sixteenth.
private let marching: [(Double, Int)] = [(0, 0), (2, 0), (1, 1), (3, 1)]
    + (0..<16).filter { $0 % 4 != 0 }.map { (Double($0) * 0.25, 4) }

/// Two bars: stabs on every third eighth (3+3+3+3+2+2), a soft snare on 2 and 4, eighth hats.
private let threeTwoRiff: [(Double, Int)] = [0, 1.5, 3, 4.5, 6, 7].map { ($0, 5) }
    + [1, 3, 5, 7].map { ($0, 4) } + (0..<16).map { (Double($0) * 0.5, 2) }

/// A tempo that lights the flower on the beat: the beat itself, or twice or half as fast.
private func onTheBeat(_ found: Double, _ bpm: Double) -> Bool {
    [bpm, bpm * 2, bpm / 2].contains { abs(found - $0) < $0 * 0.004 }
}

@Suite struct TempoTests {
    @Test func findsTheTempoOfAClip() {
        for bpm in [92.0, 100, 128, 140] {
            let est = Tempo.estimate(samples: band(bpm: bpm, seconds: 30), sampleRate: 44_100)
            #expect(est != nil)
            #expect(abs((est?.bpm ?? 0) - bpm) < 0.35, "\(bpm) → \(est?.bpm ?? 0)")
            #expect((est?.confidence ?? 0) > 0.3)
        }
    }

    @Test func findsTheTempoOfOtherGrooves() {
        // Hip-hop: kick on 1, the "and" of 2 and the "a" of 3; snare on 2 and 4; swung sixteenth hats.
        var hip: [(Double, Int)] = [(0, 0), (1.5, 0), (2.75, 0), (1, 1), (3, 1)]
        for k in 0..<16 { hip.append((Double(k) * 0.25 + (k % 2 == 1 ? 0.06 : 0), 2)) }
        // House: four on the floor, hats between, a clap on 2 and 4.
        var house: [(Double, Int)] = [(0, 0), (1, 0), (2, 0), (3, 0), (1, 1), (3, 1)]
        for k in 0..<4 { house.append((Double(k) + 0.5, 2)) }
        // A ballad: soft chords on every beat, a low note on 1 and 3, nothing sharp at all.
        let ballad: [(Double, Int)] = [(0, 3), (1, 3), (2, 3), (3, 3)]
        for (bpm, hits, name) in [(87.0, hip, "hip-hop"), (124.0, house, "house"), (72.0, ballad, "ballad")] {
            let est = Tempo.estimate(samples: groove(bpm: bpm, seconds: 30, hits: hits), sampleRate: 22_050)
            #expect(abs((est?.bpm ?? 0) - bpm) < 0.4, "\(name) at \(bpm) → \(est?.bpm ?? 0)")
        }
    }

    @Test func fastSongsPulseAtHalfTime() {
        let est = Tempo.estimate(samples: band(bpm: 171, seconds: 30), sampleRate: 44_100)
        #expect(abs((est?.bpm ?? 0) - 85.5) < 0.3, "\(est?.bpm ?? 0)")
    }

    /// Busy sixteenths repeat every few sixteenths, so a clip can be most like itself 3/4, 5/4 or 3/2
    /// of a beat later. A grid at that period lands on the beat, then off it, by turns: the glow looks
    /// random. Only the beat itself (or its double or half, which still land on it) will do.
    @Test func findsTheBeatUnderBusySixteenths() {
        for bpm in [92.0, 104, 118, 126, 134] {
            let est = Tempo.estimate(samples: groove(bpm: bpm, seconds: 30, hits: marching), sampleRate: 22_050)
            #expect(onTheBeat(est?.bpm ?? 0, bpm), "\(bpm) → \(est?.bpm ?? 0)")
        }
    }

    /// A riff on every third eighth (3+3+3+3+2+2 over two bars) over a soft backbeat: the clip repeats
    /// every 1.5 beats more than every beat. The beat is still the beat (a 142 BPM song had been read
    /// as 94.6, two thirds of it).
    @Test func findsTheBeatUnderAThreeAgainstTwoRiff() {
        for bpm in [118.0, 134, 142, 150] {
            let est = Tempo.estimate(samples: groove(bpm: bpm, seconds: 30, hits: threeTwoRiff, cycle: 8), sampleRate: 22_050)
            #expect(onTheBeat(est?.bpm ?? 0, bpm), "\(bpm) → \(est?.bpm ?? 0)")
        }
    }

    /// Swing and 6/8 move in threes: two thirds of their beat is not the beat either, and checking
    /// for 3-against-2 must not take them there.
    @Test func swingAndSixEightKeepTheirBeat() {
        let triplets = (0..<12).map { (Double($0) / 3, 2) }
        let shuffle: [(Double, Int)] = [(0, 0), (2, 0), (1, 1), (3, 1)] + triplets
        let sixEight: [(Double, Int)] = [(0, 0), (1, 1), (2, 0), (3, 1), (2.0 / 3, 4), (5.0 / 3, 4)] + triplets
        for (hits, name) in [(shuffle, "shuffle"), (sixEight, "6/8")] {
            for bpm in [72.0, 92, 118, 134] {
                let est = Tempo.estimate(samples: groove(bpm: bpm, seconds: 30, hits: hits), sampleRate: 22_050)
                #expect(onTheBeat(est?.bpm ?? 0, bpm), "\(name) at \(bpm) → \(est?.bpm ?? 0)")
            }
        }
    }

    @Test func silenceHasNoTempo() {
        #expect(Tempo.estimate(samples: [Float](repeating: 0, count: 44_100 * 30), sampleRate: 44_100) == nil)
        #expect(Tempo.estimate(samples: [Float](repeating: 0.1, count: 1000), sampleRate: 44_100) == nil)
    }
}

@Suite struct RhythmTests {
    /// From the clip to the song: the tempo heard in a 3-against-2 riff, lined up by singing that
    /// comes in on the bar, puts every beat of the song on a real beat.
    @Test func aClipsBeatsLandOnTheSongsBeats() {
        let bpm = 150.0, phase = 0.37
        let est = Tempo.estimate(samples: groove(bpm: bpm, seconds: 30, hits: threeTwoRiff, cycle: 8), sampleRate: 22_050)
        let r = Rhythm.make(tempo: est, lines: sung(bpm: bpm, phase: phase, seconds: 200), synced: true, duration: 200)
        let worst = r.beats.map { off($0, bpm: bpm, phase: phase) }.max() ?? 1
        #expect(worst < 0.03, "\(r.bpm) BPM: a beat \(worst) s off the song's")
    }

    /// Rap: each line comes in on the bar, then a run of syllables on swung sixteenths and triplets,
    /// most of them between the beats. The grid is still right, so the beat should still be sure.
    @Test func rappedLinesAreStillSure() {
        let bpm = 88.0, p = 60 / bpm, phase = 0.31
        var rng = SplitMix64(seed: 11)
        var lines: [LyricLine] = []
        var bar = 4
        while Double(bar * 4) * p + phase < 170 {
            let start = phase + Double(bar * 4) * p + Double(rng.unit()) * 0.04 - 0.03
            var t = start
            var words: [LyricWord] = []
            for _ in 0..<14 {
                words.append(LyricWord(text: "yeah", time: t, end: t + p * 0.2))
                t += p * [0.25, 0.33, 0.5, 0.25, 0.75][Int(rng.unit() * 4.99)]
            }
            lines.append(LyricLine(time: start, text: "line \(bar)", end: t, words: words))
            bar += 2
        }
        let r = Rhythm.make(tempo: .init(bpm: bpm, confidence: 0.9, punch: 0.9), lines: lines, synced: true, duration: 180)
        #expect(r.sure > 0.5, "\(r.sure)")
        let worst = lines.map { l in r.beats.map { abs($0 - l.time) }.min()! }.max()!
        #expect(worst < 0.06, "line starts are on beats: \(worst)")
    }

    /// Lyrics timed by someone tapping along carelessly: nothing lines up, so it should not be sure.
    @Test func scatteredTimingsAreNotSure() {
        var rng = SplitMix64(seed: 5)
        var lines: [LyricLine] = []
        var t = 6.0
        while t < 170 {
            let words = (0..<6).map { k in LyricWord(text: "w", time: t + Double(k) * 0.37 + Double(rng.unit()) * 0.3, end: nil) }
            lines.append(LyricLine(time: t, text: "line", end: t + 3, words: words))
            t += 3.1 + Double(rng.unit()) * 2.3
        }
        let r = Rhythm.make(tempo: .init(bpm: 96, confidence: 0.9, punch: 0.9), lines: lines, synced: true, duration: 180)
        #expect(r.sure < 0.5, "\(r.sure)")
    }

    /// The distance from `t` to the nearest beat of a grid.
    func off(_ t: Double, bpm: Double, phase: Double) -> Double {
        let p = 60 / bpm
        let x = (t - phase) / p
        return abs(x - x.rounded()) * p
    }

    @Test func beatsLineUpWithTheSinging() {
        let lines = sung(bpm: 120, phase: 0.23, seconds: 200)
        let r = Rhythm.make(tempo: .init(bpm: 120, confidence: 0.8, punch: 0.8), lines: lines, synced: true, duration: 200)
        #expect(abs(r.bpm - 120) < 0.001)
        #expect(r.beats.count > 380 && r.beats.count < 402)
        let worst = r.beats.map { off($0, bpm: 120, phase: 0.23) }.max() ?? 1
        #expect(worst < 0.025, "worst \(worst)")
        #expect(r.sure > 0.6)
        // The first beat of each bar is where the lines start.
        for l in lines.prefix(10) {
            let k = r.beats.indices.min { abs(r.beats[$0] - l.time) < abs(r.beats[$1] - l.time) }!
            #expect(((k - r.downbeat) % 4 + 4) % 4 == 0)
            #expect(r.strengths[k] >= r.strengths.max()! * 0.86)
        }
    }

    /// The clip's tempo is a little off (or the band speeds up): following the lyrics keeps the
    /// beats on the singing all the way through, instead of drifting off.
    @Test func followsTheSongWhenTheTempoIsSlightlyOff() {
        let lines = sung(bpm: 120.4, phase: 0.1, seconds: 220)
        let r = Rhythm.make(tempo: .init(bpm: 120, confidence: 0.8, punch: 0.8), lines: lines, synced: true, duration: 220)
        let inside = r.beats.filter { $0 > lines.first!.time && $0 < lines.last!.time }
        let worst = inside.map { off($0, bpm: 120.4, phase: 0.1) }.max() ?? 1
        #expect(worst < 0.07, "worst \(worst)")
        // Spacing stays even: no beat is ever doubled or skipped.
        let gaps = zip(r.beats, r.beats.dropFirst()).map { $1 - $0 }
        #expect(gaps.allSatisfy { $0 > 0.42 && $0 < 0.58 })
    }

    @Test func withoutLyricsItIsAnEvenBeat() {
        let r = Rhythm.make(tempo: .init(bpm: 128, confidence: 0.7, punch: 0.9), lines: [], synced: false, duration: 180)
        let gaps = zip(r.beats, r.beats.dropFirst()).map { $1 - $0 }
        #expect(gaps.allSatisfy { abs($0 - 60 / 128) < 1e-9 })
        #expect(r.sure <= 0.4)
    }

    @Test func unsyncedLyricsAreNotUsedForTiming() {
        let lines = [LyricLine(time: 13.37, text: "spread out evenly"), LyricLine(time: 40.1, text: "not really sung here")]
        let r = Rhythm.make(tempo: .init(bpm: 100, confidence: 0.7, punch: 0.8), lines: lines, synced: false, duration: 120)
        #expect(abs(r.beats[0]) < 1e-9)
        #expect(r.sure <= 0.4)
    }

    @Test func noTempoAtAllStillGivesAGentleBeat() {
        let r = Rhythm.make(tempo: nil, lines: [], synced: false, duration: 90)
        #expect(r.bpm == 100)
        #expect(r.beats.count == 150)
        #expect(r.sure <= 0.25)
    }

    @Test func survivesASaveAndLoad() throws {
        let r = Rhythm.make(tempo: .init(bpm: 111, confidence: 0.5, punch: 0.6), lines: sung(bpm: 111, phase: 0.05, seconds: 90), synced: true, duration: 90)
        let back = try JSONDecoder().decode(Rhythm.self, from: JSONEncoder().encode(r))
        #expect(back == r)
    }
}

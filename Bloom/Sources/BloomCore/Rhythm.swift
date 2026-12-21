import Foundation
import Accelerate

/// The song's tempo, from a short clip of it (Apple's free 30-second preview): no listening to the
/// Mac's sound, so no permission is needed.
public enum Tempo {
    public struct Estimate: Codable, Equatable, Sendable {
        /// Beats per minute, folded into 70…160 so the flower pulses at a pace that reads as the beat.
        public var bpm: Double
        /// 0…1: how clearly the clip has a steady beat.
        public var confidence: Float
        /// 0…1: how hard the beat hits (a ballad is soft, a club track is punchy).
        public var punch: Float
        public init(bpm: Double, confidence: Float, punch: Float) {
            self.bpm = bpm; self.confidence = confidence; self.punch = punch
        }
    }

    /// How much new sound starts in each frame (spectral flux), `fps` frames a second.
    static func onsets(_ x: [Float], sampleRate: Double) -> (env: [Float], fps: Double) {
        let d = max(1, Int((sampleRate / 11025).rounded()))
        let sr = sampleRate / Double(d)
        let n = 1024, hop = 128
        let fps = sr / Double(hop)
        guard x.count / d > n * 4,
              let dft = try? vDSP.DiscreteFourierTransform(count: n, direction: .forward,
                                                            transformType: .complexComplex, ofType: Float.self)
        else { return ([], fps) }
        var y = [Float](repeating: 0, count: x.count / d)
        for i in y.indices {
            var s: Float = 0
            for j in 0..<d { s += x[i * d + j] }
            y[i] = s / Float(d)
        }
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
        let zeros = [Float](repeating: 0, count: n)
        var frame = [Float](repeating: 0, count: n)
        var re = [Float](repeating: 0, count: n), im = [Float](repeating: 0, count: n)
        var prev = [Float](repeating: 0, count: n / 2), mag = [Float](repeating: 0, count: n / 2)
        var env: [Float] = []
        env.reserveCapacity(y.count / hop)
        var i = 0, first = true
        while i + n <= y.count {
            vDSP.multiply(window, y[i..<(i + n)], result: &frame)
            dft.transform(inputReal: frame, inputImaginary: zeros, outputReal: &re, outputImaginary: &im)
            var flux: Float = 0
            for k in 1..<(n / 2) {
                mag[k] = log(1 + 30 * (re[k] * re[k] + im[k] * im[k]).squareRoot())
                flux += max(0, mag[k] - prev[k])
            }
            env.append(first ? 0 : flux)
            first = false
            swap(&prev, &mag)
            i += hop
        }
        // Only what stands out from its surroundings: subtract a local average, keep the rises.
        let w = max(Int(fps * 0.4), 1)
        var sum = [Float](repeating: 0, count: env.count + 1)
        for (k, v) in env.enumerated() { sum[k + 1] = sum[k] + v }
        var out = env
        for k in env.indices {
            let a = max(k - w, 0), b = min(k + w + 1, env.count)
            out[k] = max(0, env[k] - (sum[b] - sum[a]) / Float(b - a))
        }
        let top = out.max() ?? 0
        if top > 0 { vDSP.divide(out, top, result: &out) }
        return (out, fps)
    }

    /// The tempo of a clip of music (mono samples). Nil when it is too short or has no steady beat.
    public static func estimate(samples: [Float], sampleRate: Double) -> Estimate? {
        let (env, fps) = onsets(samples, sampleRate: sampleRate)
        let count = env.count
        guard count > Int(fps * 8) else { return nil }
        let minLag = Int(fps * 60 / 200), maxLag = Int(fps * 60 / 55) + 1
        guard 2 * maxLag + 2 < count else { return nil }
        var ac = [Float](repeating: 0, count: 2 * maxLag + 2)
        env.withUnsafeBufferPointer { e in
            for lag in 1..<ac.count {
                let len = count - lag
                ac[lag] = vDSP.dot(UnsafeBufferPointer(rebasing: e[0..<len]),
                                   UnsafeBufferPointer(rebasing: e[lag..<(lag + len)])) / Float(len)
            }
        }
        // The best period: strong self-similarity, backed up at twice the period, near a usual tempo.
        var best = minLag, bestScore: Float = -1
        for lag in minLag...maxLag {
            let bpm = 60 * fps / Double(lag)
            let prior = Float(exp(-0.5 * pow(log2(bpm / 115) / 0.85, 2)))
            let s = (ac[lag] + 0.5 * ac[2 * lag]) * prior
            if s > bestScore { bestScore = s; best = lag }
        }
        guard bestScore > 0 else { return nil }
        // Fine-tune: the period at which the onsets line up best, folded over the whole clip.
        func fold(_ p: Double) -> (lift: Float, contrast: Float) {
            let bins = 40
            var h = [Float](repeating: 0, count: bins)
            for k in 0..<count {
                let ph = Double(k).truncatingRemainder(dividingBy: p) / p
                h[min(Int(ph * Double(bins)), bins - 1)] += env[k]
            }
            var s = h
            for b in 0..<bins { s[b] = 0.25 * h[(b + bins - 1) % bins] + 0.5 * h[b] + 0.25 * h[(b + 1) % bins] }
            let mx = s.max() ?? 0, mean = s.reduce(0, +) / Float(bins)
            return (mx - mean, (mx - mean) / max(mx + mean, 1e-9))
        }
        var period = Double(best), lift: Float = -1, contrast: Float = 0
        let steps = 240
        for k in 0...steps {
            let p = Double(best) * (0.96 + 0.08 * Double(k) / Double(steps))
            let f = fold(p)
            if f.lift > lift { lift = f.lift; contrast = f.contrast; period = p }
        }
        var bpm = 60 * fps / period
        while bpm >= 160 { bpm /= 2 }
        while bpm < 70 { bpm *= 2 }
        // Most music is made to a grid: a tempo within a hair of a half beat per minute is that tempo.
        let snapped = (bpm * 2).rounded() / 2
        if abs(bpm - snapped) < 0.12 { bpm = snapped }
        let sure = min(max((contrast - 0.08) / 0.3, 0), 1)
        return Estimate(bpm: bpm, confidence: sure, punch: min(max(0.45 + contrast * 1.3, 0.45), 1))
    }
}

/// When every beat of the song falls, its accents, and its big moments ("drops"), worked out from the
/// tempo and the synced lyrics. The scene plays it against the song's clock.
public struct Rhythm: Codable, Equatable, Sendable {
    public var bpm: Double
    /// Beat times, in seconds into the song.
    public var beats: [Double]
    /// How hard each beat lands, 0…1: the first beat of each bar hardest.
    public var strengths: [Float]
    /// Every 4th beat starting here is the first of a bar.
    public var downbeat: Int
    /// The big moments: choruses coming in, the song returning after a break.
    public var drops: [Double]
    /// 0…1: how sure we are the beats line up with the song.
    public var sure: Float

    public var period: Double { 60 / bpm }

    public init(bpm: Double, beats: [Double], strengths: [Float], downbeat: Int, drops: [Double], sure: Float) {
        self.bpm = bpm; self.beats = beats; self.strengths = strengths
        self.downbeat = downbeat; self.drops = drops; self.sure = sure
    }

    static func accent(_ k: Int, downbeat: Int) -> Float {
        switch ((k - downbeat) % 4 + 4) % 4 {
        case 0: return 1
        case 2: return 0.72
        default: return 0.5
        }
    }

    /// An even beat with nothing to line it up with.
    public static func steady(bpm: Double = 100, duration: Double, punch: Float = 0.75) -> Rhythm {
        let p = 60 / bpm
        let end = duration > 1 ? duration : 900
        let beats = stride(from: 0.0, to: end, by: p).map { $0 }
        let strengths = beats.indices.map { accent($0, downbeat: 0) * punch }
        // A big moment every sixteen bars, after an eight-bar opening.
        let drops = stride(from: 32, to: beats.count, by: 64).map { beats[$0] }.filter { $0 < end - 20 }
        return Rhythm(bpm: bpm, beats: beats, strengths: strengths, downbeat: 0, drops: drops, sure: 0.2)
    }

    /// The song's rhythm. `lines` are as the lyrics service gave them: `words` are real timings only
    /// when present before any estimating. Unsynced lyrics carry no timing, so they are not used.
    public static func make(tempo: Tempo.Estimate?, fallbackBPM: Double = 0, lines: [LyricLine],
                            synced: Bool, duration: Double) -> Rhythm {
        let punch = tempo?.punch ?? 0.75
        let timed = synced ? lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } : []
        let realWords = timed.contains { !$0.words.isEmpty }

        // What the lyrics say about when things land: lines start, and (when known) words.
        var onsets: [(t: Double, w: Double)] = timed.map { ($0.time, 1.5) }

        var bpm = tempo?.bpm ?? 0
        if bpm <= 0, fallbackBPM > 0 { bpm = fallbackBPM }
        if realWords {
            let p = bpm > 0 ? 60 / bpm : 0.6
            for l in timed {
                for w in l.words {
                    let held = (w.end ?? w.time + 0.2) - w.time
                    onsets.append((w.time, 0.5 + min(max(held, 0) / p, 1)))     // held notes land on the beat
                }
            }
        }
        if bpm <= 0, realWords, let guess = tempoFromOnsets(onsets.map(\.t)) { bpm = guess }
        guard bpm > 0 else { return steady(duration: duration, punch: punch).withDrops(from: timed) }
        while bpm >= 160 { bpm /= 2 }
        while bpm < 70 { bpm *= 2 }
        let p = 60 / bpm
        guard onsets.count >= 4 else {
            var r = steady(bpm: bpm, duration: duration, punch: punch)
            r.sure = tempo == nil ? 0.2 : 0.35
            return r.withDrops(from: timed)
        }

        // The grid's phase from all of them, then followed through the song so it never drifts.
        func resultant(_ weight: (Double) -> Double) -> (angle: Double, length: Double, mass: Double) {
            var c = 0.0, s = 0.0, m = 0.0
            for o in onsets {
                let w = o.w * weight(o.t)
                let a = 2 * Double.pi * o.t / p
                c += w * cos(a); s += w * sin(a); m += w
            }
            return (atan2(s, c), m > 0 ? hypot(c, s) / m : 0, m)
        }
        let global = resultant { _ in 1 }
        let t0 = global.angle / (2 * .pi) * p
        let last = onsets.map(\.t).max() ?? 0
        let end = duration > 1 ? duration : max(last + 30, 300)

        func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }
        let step = 8.0
        var centres: [Double] = [], shift: [Double?] = []
        var c = 0.0
        while c <= end + step {
            let local = resultant { t in exp(-0.5 * pow((t - c) / 12, 2)) }
            centres.append(c)
            shift.append(local.mass >= 3 && local.length >= 0.25 ? wrap(local.angle - global.angle) : nil)
            c += step
        }
        // Unwrap one window from the next, never moving more than a little at a time.
        var offsets = [Double](repeating: 0, count: centres.count)
        var known = shift.enumerated().compactMap { $0.element == nil ? nil : $0.offset }
        if known.isEmpty { known = [0]; shift[0] = 0 }
        var prevAngle = shift[known[0]]!
        for k in known {
            let a = prevAngle + max(min(wrap(shift[k]! - prevAngle), 0.75), -0.75)
            offsets[k] = a; prevAngle = a
        }
        for k in offsets.indices where shift[k] == nil {               // fill the gaps between
            let before = known.last { $0 < k }, after = known.first { $0 > k }
            switch (before, after) {
            case let (b?, a?): offsets[k] = offsets[b] + (offsets[a] - offsets[b]) * Double(k - b) / Double(a - b)
            case let (b?, nil): offsets[k] = offsets[b]
            case let (nil, a?): offsets[k] = offsets[a]
            default: break
            }
        }
        var smooth = offsets
        for k in offsets.indices {
            let a = offsets[max(k - 1, 0)], b = offsets[min(k + 1, offsets.count - 1)]
            smooth[k] = 0.25 * a + 0.5 * offsets[k] + 0.25 * b
        }
        func delta(_ t: Double) -> Double {
            let x = min(max(t / step, 0), Double(centres.count - 1))
            let i = min(Int(x), centres.count - 2), f = x - Double(i)
            return (smooth[i] + (smooth[i + 1] - smooth[i]) * f) / (2 * .pi) * p
        }
        var beats: [Double] = []
        var k = (-t0 / p).rounded(.up)
        while true {
            let g = t0 + k * p
            if g > end { break }
            let b = g + delta(g)
            if b >= 0, b > (beats.last ?? -1) + 0.5 * p { beats.append(b) }
            k += 1
        }
        guard !beats.isEmpty else { return steady(bpm: bpm, duration: duration, punch: punch) }

        func nearest(_ t: Double) -> Int {
            var lo = 0, hi = beats.count - 1
            while hi - lo > 1 { let m = (lo + hi) / 2; if beats[m] < t { lo = m } else { hi = m } }
            return abs(beats[lo] - t) <= abs(beats[hi] - t) ? lo : hi
        }
        // Lines, and above all the chorus, start on the first beat of a bar.
        let starts = sectionStarts(timed)
        var votes = [Double](repeating: 0, count: 4)
        for (i, l) in timed.enumerated() {
            let b = nearest(l.time)
            guard abs(beats[b] - l.time) < 0.3 * p else { continue }
            votes[b % 4] += starts.contains(i) ? 3 : 1
        }
        let down = votes.indices.max { votes[$0] < votes[$1] } ?? 0

        let chorus = Set(chorusLines(timed))
        var strengths = beats.indices.map { accent($0, downbeat: down) * punch }
        for (i, l) in timed.enumerated() where chorus.contains(i) {      // the chorus hits harder
            let from = nearest(l.time), to = nearest(LyricStage.saidEnd(l))
            for b in from...max(from, to) { strengths[b] = min(strengths[b] * 1.15, 1) }
        }
        // How sure: how tightly the singing sits on the beats as followed (line starts above all —
        // rapped or run syllables fall between beats even when the grid is right).
        func fit(_ ts: [Double]) -> Double {
            guard ts.count >= 4 else { return 0 }
            var c = 0.0, s = 0.0
            for t in ts {
                let a = 2 * Double.pi * (t - beats[nearest(t)]) / p
                c += cos(a); s += sin(a)
            }
            return hypot(c, s) / Double(ts.count)
        }
        let lineFit = fit(timed.map(\.time))
        let wordFit = realWords ? fit(timed.flatMap { $0.words.map(\.time) }) : 0
        let sure = Float(min(max(max(lineFit * 1.8, wordFit * 3), 0.2), 1)) * (tempo.map { 0.6 + 0.4 * $0.confidence } ?? 0.7)
        var r = Rhythm(bpm: bpm, beats: beats, strengths: strengths, downbeat: down, drops: [], sure: sure)
        r = r.withDrops(from: timed)
        if r.drops.isEmpty {
            // No chorus to go by: a big moment every sixteen bars, after an eight-bar opening.
            r.drops = stride(from: down + 32, to: beats.count, by: 64).map { beats[$0] }.filter { $0 < end - 20 }
        }
        return r
    }

    /// The big moments from the lyrics: a chorus coming in, or the singing coming back after a
    /// break. Each lands on the nearest first beat of a bar, at least 20 s apart.
    func withDrops(from lines: [LyricLine]) -> Rhythm {
        guard !lines.isEmpty, !beats.isEmpty else { return self }
        var moments: [Double] = Self.sectionStarts(lines).map { lines[$0].time }
        for i in lines.indices.dropFirst() where lines[i].time - LyricStage.saidEnd(lines[i - 1]) > 12 {
            moments.append(lines[i].time)
        }
        moments.sort()
        var out: [Double] = []
        for m in moments where m > 12 {
            // The bar line at or just before it (a singer often comes in a little ahead).
            var best: Double? = nil
            for (k, b) in beats.enumerated() where ((k - downbeat) % 4 + 4) % 4 == 0 && abs(b - m) <= 2.2 * period {
                if best == nil || abs(b - m) < abs(best! - m) { best = b }
            }
            let at = best ?? m
            if let l = out.last, at - l < 20 { continue }
            out.append(at)
        }
        var r = self
        r.drops = Array(out.prefix(10))
        return r
    }

    static func key(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " })
            .split(separator: " ").joined(separator: " ")
    }

    /// Lines that come round again later in the song: the chorus.
    static func chorusLines(_ lines: [LyricLine]) -> [Int] {
        var count: [String: Int] = [:]
        let keys = lines.map { key($0.text) }
        for k in keys where k.count >= 8 && k.contains(" ") { count[k, default: 0] += 1 }
        return keys.indices.filter { (count[keys[$0]] ?? 0) >= 2 }
    }

    /// Where each chorus comes in: a repeated line right after lines that are not, or after a pause.
    static func sectionStarts(_ lines: [LyricLine]) -> Set<Int> {
        let chorus = Set(chorusLines(lines))
        var out = Set<Int>()
        for i in lines.indices where chorus.contains(i) {
            if i == 0 || !chorus.contains(i - 1) || lines[i].time - LyricStage.saidEnd(lines[i - 1]) > 6 { out.insert(i) }
        }
        return out
    }

    /// A tempo from word timings alone (when there is no clip to measure): the most regular gap.
    static func tempoFromOnsets(_ times: [Double]) -> Double? {
        guard times.count > 24, let last = times.max() else { return nil }
        let fps = 100.0, n = Int(last * fps) + 20
        guard n > Int(fps * 60 / 60) * 2 else { return nil }     // too short to measure gaps of up to a second
        var x = [Float](repeating: 0, count: n)
        for t in times {
            let c = Int(t * fps)
            for d in -3...3 where c + d >= 0 && c + d < n { x[c + d] += Float(exp(-Double(d * d) / 4.5)) }
        }
        var best = 0.0, bestScore: Float = 0
        for lag in Int(fps * 60 / 180)...Int(fps * 60 / 60) {
            var s: Float = 0
            for i in 0..<(n - lag) { s += x[i] * x[i + lag] }
            let bpm = 60 * fps / Double(lag)
            s *= Float(exp(-0.5 * pow(log2(bpm / 105) / 0.7, 2)))
            if s > bestScore { bestScore = s; best = bpm }
        }
        return best > 0 ? best : nil
    }
}

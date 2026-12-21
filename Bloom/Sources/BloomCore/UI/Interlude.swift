import SwiftUI

/// The quiet stretches of a song, when nobody is singing: before the first line, the long breaks
/// between lines, and after the last one (the whole song, when it has no words). Three dots take the
/// lyrics' place then, and light up one after another, so the last is bright as the singing starts.
/// Everything is a function of the song's position, like the lyrics, so it is smooth and survives seeking.
public enum Interlude {
    public struct Gap: Equatable {
        public let start: Double
        public let end: Double           // when the words start again (∞: they never do, and the dots stay dim)
        public init(start: Double, end: Double) { self.start = start; self.end = end }
    }

    /// The shortest quiet that gets the dots.
    public static let shortest = 5.0

    /// Lines with something to sing ("♪" and the like are not words).
    static func sung(_ l: LyricLine) -> Bool { l.text.contains { $0.isLetter || $0.isNumber } }

    /// When a shown line has faded away completely (as the lyrics view shows it).
    static func gone(_ lines: [LyricLine], _ j: Int) -> Double {
        let l = lines[j]
        let next = j + 1 < lines.count ? lines[j + 1].time : .infinity
        let exitAt = max(min(LyricStage.saidEnd(l) + 0.55, next - LyricStage.lead), l.time + 0.3)
        return exitAt + LyricStage.fade
    }

    /// The quiet stretches. One with no words after it (the outro, or a song with no words at all)
    /// never ends: its dots stay dim, since nothing is about to be sung.
    public static func gaps(in lines: [LyricLine], duration: Double) -> [Gap] {
        let lines = lines.filter(sung)
        guard let first = lines.first else { return [Gap(start: 0, end: .infinity)] }
        var out: [Gap] = []
        if first.time >= shortest { out.append(Gap(start: 0, end: first.time)) }
        for j in lines.indices {
            let from = gone(lines, j)
            let to = j + 1 < lines.count ? lines[j + 1].time : .infinity
            // A short outro (the song ends soon after the last line) gets no dots.
            let quietUntil = to.isFinite || duration <= 0 ? to : duration
            if quietUntil - from >= shortest { out.append(Gap(start: from, end: to)) }
        }
        return out
    }

    public static func gap(at t: Double, in lines: [LyricLine], duration: Double) -> Gap? {
        gaps(in: lines, duration: duration).first { t >= $0.start && t < $0.end + 0.4 }
    }

    /// When the dots begin to light, and when the last is fully lit: a little after the quiet starts,
    /// and just before the next line slides in.
    static let appear = 0.7, ready = 0.5

    /// How lit dot `k` (0, 1, 2) is at `t`: 0 dim … 1 fully lit. They light one after another, slowly,
    /// across the quiet, so all three are bright as the words start. With no words to come they stay dim.
    public static func light(_ k: Int, in g: Gap, at t: Double) -> Double {
        guard g.end.isFinite else { return 0 }
        let from = g.start + appear, to = max(g.end - ready, from + 0.3)
        let each = (to - from) / Double(dots)
        return LyricStage.smooth((t - from - Double(k) * each) / each)
    }

    public static let dots = 3

    /// The glow on the beat: a kick that dies away (0 when the beats aren't known).
    static func beatPulse(at t: Double, beats: [Double]) -> Double {
        var lo = 0, hi = beats.count - 1, last: Double?
        while lo <= hi { let m = (lo + hi) / 2; if beats[m] <= t { last = beats[m]; lo = m + 1 } else { hi = m - 1 } }
        guard let b = last else { return 0 }
        return exp(-(t - b) * 5)
    }

    // MARK: Drawing

    /// Three dots in the lyrics' own look: the same matte paper, dim like a letter not yet sung, and
    /// lit with the same rose glow as a sung one. They breathe while dim, swell a little on the beat
    /// once lit, and leave the way a sung line does: rising a little as they fade.
    static func draw(_ g: inout GraphicsContext, size: CGSize, gap: Gap, time t: Double,
                     pulse: Double, scale: CGFloat) {
        let s = Double(scale)
        let shown = LyricStage.smooth((t - gap.start) / appear)
        let leave = LyricStage.smooth((t - (gap.end - 0.45)) / 0.75)
        guard shown * (1 - leave) > 0.002 else { return }
        let d = 15 * s, step = 34 * s
        let y = Double(size.height) / 2 - leave * 24 * s
        let paper = GraphicsContext.Shading.tiledImage(Image(nsImage: Grain.image), scale: 0.5)
        for k in 0..<dots {
            let lit = light(k, in: gap, at: t)
            let breathe = 1 + 0.05 * sin(t * 1.5 - Double(k) * 0.8) * (1 - lit)
            let size = d * (0.82 + 0.18 * lit) * breathe * (1 + 0.1 * pulse * lit)
            let x = d / 2 + 2 * s + Double(k) * step
            var c = g
            c.opacity = shown * (1 - leave) * (0.2 + 0.8 * lit)
            if lit > 0.02 {
                c.addFilter(.shadow(color: Palette2.rose.opacity((0.8 + 0.2 * pulse) * lit), radius: (10 + 4 * pulse) * s))
                c.addFilter(.shadow(color: .white.opacity(0.35 * lit), radius: 2.5 * s))
            }
            c.fill(Path(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)), with: paper)
        }
    }
}

/// The three dots, drawn where the lyrics go.
public struct InterludeDots: View {
    @ObservedObject var model: NowPlayingModel
    let time: Double
    let scale: CGFloat
    public init(model: NowPlayingModel, time: Double, scale: CGFloat) { self.model = model; self.time = time; self.scale = scale }

    public var body: some View {
        if let gap = Interlude.gap(at: time, in: model.lyrics, duration: model.duration) {
            let pulse = Interlude.beatPulse(at: time, beats: model.rhythm?.beats ?? [])
            Canvas { g, size in
                Interlude.draw(&g, size: size, gap: gap, time: time, pulse: pulse, scale: scale)
            }
            .allowsHitTesting(false)
        }
    }
}

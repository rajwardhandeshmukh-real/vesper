import SwiftUI

/// When and how one letter is sung. Each letter of a shown line carries one, for the text renderer.
struct LetterTime: TextAttribute {
    /// The light fills the letter, left to right, from `start` over `span`: the letters of a word one
    /// after another, across the time the word is held.
    var start: Double
    var span: Double
    /// When its word ends (the glow lingers a little after) and when it began.
    var end: Double
    var wordStart: Double
    /// Its word in the line, and its place among that word's `count` letters.
    var word: Int
    var index: Int
    var count: Int
    /// Its place among the line's `total` letters, both voices (the second voice after the first).
    var order: Int
    var total: Int
    /// How much its word is a held note (0 … 1), and whether it is quick (lit all at once).
    var held: Double
    var quick: Bool
    /// When it begins to rise into place.
    var appear: Double
    /// 0: the main voice; 1: the second voice.
    var voice: Int
}

/// A letter, or the space between two words, and how big its word is drawn.
struct SungLetter: Equatable {
    let text: String
    let time: LetterTime?
    let size: Double
}

/// How a letter looks at one moment.
struct LetterState: Equatable {
    /// How far the light has filled it, 0 … 1.
    var fill: Double
    /// Its glow, 0 … about 1 (a little more on the beat).
    var glow: Double
    /// Its size against normal (held notes swell, quick words snap).
    var swell: Double
    /// How far it has moved from its word's middle while held, in ems.
    var spread: Double
    /// How far below its place it is while rising in, in points at scale 1.
    var dy: Double
    var opacity: Double
    /// In points at scale 1.
    var blur: Double
    /// How far it has broken into dust as its line goes: 0 whole, 1 gone.
    var away: Double
}

/// One speck of the glowing dust a letter breaks into as its line goes.
struct Speck: Equatable {
    /// Where it is, in ems from the top left of the letter's box (x across, y down).
    var x: Double
    var y: Double
    /// Its radius in ems, and how bright it is, 0 … 1.
    var radius: Double
    var opacity: Double
}

/// How the lyrics look as they are sung. Everything is a function of the song's position, so it is
/// smooth, survives seeking, and can be tested.
enum LyricLook {
    /// An unsung letter's opacity.
    static let dim = 0.22
    /// Rising in: how far below it starts, how long it takes, how blurred it starts.
    static let rise = 14.0, riseTime = 0.45, riseBlur = 4.0
    /// Going (over `LyricStage.leave`): the letter shrinks this much in the flat view and softens this
    /// much (points at scale 1) as it breaks into dust, gone a little after halfway.
    static let dustShrink = 0.18, dustBlur = 2.0, dustFade = 1.7
    /// The dust: specks a letter, how far they rise and drift (in ems), and how big they are.
    static let specks = 6, dustRiseLeast = 0.6, dustRiseMost = 1.3, dustDrift = 0.35, speckSize = 0.045
    /// A held note swells this much; a quick word snaps this much over `quickTime`.
    static let heldSwell = 0.05, quickSwell = 0.04, quickTime = 0.22
    /// While a note is held its letters spread: this much a letter, and no more than `spreadMost` at
    /// the edges, so the spaces round the word stay clear.
    static let spreadStep = 0.015, spreadMost = 0.05
    /// The glow when the album has no real colour, and the second voice's when it has only one.
    static let rose = RGB(1.0, 0.45, 0.72), blush = RGB(1.0, 0.74, 0.87)

    /// Every letter of both voices of a line, with when it is sung and how big.
    static func letters(for line: LyricLine) -> (main: [SungLetter], backing: [SungLetter]) {
        let mainCount = line.words.reduce(0) { $0 + $1.text.count }
        let total = mainCount + line.backing.reduce(0) { $0 + $1.text.count }
        // The letters rise in one after another, over 0.3 s at most.
        let stagger = min(0.012, 0.3 / Double(max(total, 1)))
        let main = voice(line.words, lineEnd: line.end, firstOrder: 0, total: total, voice: 0) { _, order in
            line.time - LyricStage.lead + stagger * Double(order)
        }
        // The second voice comes in when it is about to be sung: each run of its words sung together
        // rises in just before its first word.
        var runStart: [Double] = [], runFirst: [Int] = []
        var lettersBefore = 0
        for (k, w) in line.backing.enumerated() {
            let prev = k > 0 ? line.backing[k - 1] : nil
            if let p = prev, w.time - (p.end ?? p.time) <= 0.6 {
                runStart.append(runStart[k - 1]); runFirst.append(runFirst[k - 1])
            } else {
                runStart.append(w.time); runFirst.append(lettersBefore)
            }
            lettersBefore += w.text.count
        }
        let backing = voice(line.backing, lineEnd: line.end, firstOrder: mainCount, total: total, voice: 1) { k, order in
            max(line.time, runStart[k]) - LyricStage.lead + stagger * Double(order - mainCount - runFirst[k])
        }
        return (main, backing)
    }

    /// The letters of one voice. `appear(word, order)` says when a letter begins to rise in.
    static func voice(_ words: [LyricWord], lineEnd: Double?, firstOrder: Int, total: Int, voice: Int,
                      appear: (Int, Int) -> Double) -> [SungLetter] {
        var out: [SungLetter] = []
        var order = firstOrder
        for (k, w) in words.enumerated() {
            let next = k + 1 < words.count ? words[k + 1].time : (lineEnd ?? w.time + 0.7)
            let end = min(max(w.end ?? next, w.time + 0.1), w.time + 3)
            let chars = Array(w.text)
            let n = Double(max(chars.count, 1))
            let d = end - w.time
            // A slow word fills letter by letter across most of the time it is held; a quick one at once.
            let slow = d / n >= 0.07 && d >= 0.3
            let fill = slow ? d * 0.85 : min(0.12, d)
            let held = w.held
            for (c, ch) in chars.enumerated() {
                let lt = LetterTime(start: w.time + fill * Double(c) / n, span: fill / n, end: end, wordStart: w.time,
                                    word: k, index: c, count: chars.count, order: order, total: total,
                                    held: held, quick: !slow, appear: appear(k, order), voice: voice)
                out.append(SungLetter(text: String(ch), time: lt, size: w.size))
                order += 1
            }
            if k + 1 < words.count { out.append(SungLetter(text: " ", time: nil, size: w.size)) }
        }
        return out
    }

    /// How letter `lt` looks at `t`. Its line starts to go at `exitAt`, its letters over `spread`
    /// seconds in the order they were sung; `pulse` is the beat's glow (0 … 1).
    static func state(_ lt: LetterTime, at t: Double, exitAt: Double, spread: Double, pulse: Double) -> LetterState {
        let s = LyricStage.smooth
        let inAmount = s((t - lt.appear) / riseTime)
        let delay = lt.total > 1 ? spread * Double(lt.order) / Double(lt.total - 1) : 0
        let away = s((t - exitAt - delay) / LyricStage.leave)

        let fill = min(max((t - lt.start) / lt.span, 0), 1)
        let sing = s((t - lt.start) / 0.15) * (1 - s((t - lt.end) / 0.9))
        let glow = sing * (0.85 + 0.15 * min(max(pulse, 0), 1))

        // A held note swells and its letters part a little while it sounds, then settle.
        let hold = lt.held * s((t - lt.wordStart) / 0.4) * (1 - s((t - lt.end) / 0.35))
        var swell = 1 + heldSwell * hold
        if lt.quick {
            let u = (t - lt.wordStart) / quickTime
            if u > 0 && u < 1 { swell = max(swell, 1 + quickSwell * sin(.pi * u)) }
        }
        let half = Double(lt.count - 1) / 2
        let step = min(spreadStep, spreadMost / max(half, 1))
        let spread = (Double(lt.index) - half) * step * hold

        // Going, it stays where it is and softens and fades as it breaks into dust (`dust`); the flat
        // view also shrinks it (`dustShrink`), the ride ring slides its lines out its own way.
        return LetterState(
            fill: fill, glow: glow, swell: swell, spread: spread,
            dy: (1 - inAmount) * rise,
            opacity: inAmount * (1 - s(away * dustFade)),
            blur: (1 - inAmount) * riseBlur + away * dustBlur,
            away: away)
    }

    /// The dust letter `lt` has broken into, `away` of the way through going (see `LetterState.away`):
    /// a few specks from inside the letter, each floating up and a little aside its own way, slowing,
    /// and fading in and out. `width` is the letter's box, in ems. Steady: the same at the same moment.
    static func dust(_ lt: LetterTime, away: Double, width: Double) -> [Speck] {
        guard away > 0 else { return [] }
        return (0..<specks).map { k in
            let seed = lt.order * 16 + k
            let delay = 0.25 * hash(seed, 7)
            let u = min(max((away - delay) / (1 - delay), 0), 1)
            let go = 1 - (1 - u) * (1 - u)                     // quick at first, then drifting
            let up = dustRiseLeast + (dustRiseMost - dustRiseLeast) * hash(seed, 10)
            return Speck(
                x: width * hash(seed, 8) + (hash(seed, 9) - 0.5) * 2 * dustDrift * go,
                y: 0.35 + 0.55 * hash(seed, 11) - up * go,
                // Mostly fine and faint, a few bigger and brighter: dust of light, not confetti.
                radius: speckSize * (0.5 + hash(seed, 12) * hash(seed, 12) * 1.1) * (1 - 0.35 * u),
                opacity: sin(.pi * u) * (0.5 + 0.5 * hash(seed, 13)))
        }
    }

    /// A steady random number in 0 ..< 1 for letter `k`.
    static func hash(_ k: Int, _ salt: Double) -> Double {
        let x = sin(Double(k) * 12.9898 + salt * 78.233) * 43758.5453
        return x - floor(x)
    }

    /// The glow of sung words: the album's liveliest colour, made bright; and the second voice's: the
    /// album colour furthest from it in hue. Rose and blush when the album has no real colour.
    static func colours(_ palette: [RGB]) -> (main: RGB, second: RGB) {
        let lively = palette.filter { $0.hsb.s > 0.18 }
        let score: (RGB) -> Float = { $0.hsb.s * 0.7 + $0.hsb.b * 0.3 }
        guard let m = lively.max(by: { score($0) < score($1) }) else { return (rose, blush) }
        func lift(_ c: RGB) -> RGB { let (h, s, b) = c.hsb; return RGB.hsb(h, min(s, 0.72), max(b, 0.95)) }
        func apart(_ c: RGB) -> Float { let d = abs(c.hsb.h - m.hsb.h); return min(d, 1 - d) }
        let other = lively.filter { apart($0) > 0.08 }.max { apart($0) < apart($1) }
        return (lift(m), other.map(lift) ?? blush)
    }
}

extension RGB {
    var color: Color { Color(red: Double(r), green: Double(g), blue: Double(b)) }
}

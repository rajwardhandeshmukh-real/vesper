import Foundation

/// Gets timed lyrics ready to show: a second voice is split out to sing under its line, and every word is
/// given a guess at how loud it is sung, as a size.
///
/// Lyrics services never say who sings, but lyric writers put a second voice (backing vocals, an echo,
/// a featured singer over the main one) in round brackets: `Hold on (hold on)`, `(Oh) here we go`, or a
/// whole line in brackets after the line it answers. Vesper can't hear the music, so loudness is read
/// from the words too: the chorus, shouted words, long held notes.
public enum Voices {
    /// A line all in brackets joins the line before it when it is sung within this long of that line.
    public static let attachWithin = 3.0
    /// Lines stamped this close together are sung at the same time: the later one is a second voice.
    public static let together = 0.3
    /// The most words a second voice gathers from lines that follow; more stand as lines of their own.
    static let mostBacking = 14

    /// The lines ready to show: voices split, then loudness. Doing it again changes nothing.
    public static func prepare(_ lines: [LyricLine]) -> [LyricLine] {
        loudness(split(lines))
    }

    // MARK: Louder means bigger

    /// The biggest a word is drawn, against a normal word.
    public static let loudest = 1.32

    /// Gives every word (both voices) a size from how loud it is guessed to be sung: bigger in the chorus
    /// (lines that come round again), for a shouted word (in capitals, or with "!"), for a stretched
    /// spelling ("sooo") and for a long held note. Worked out afresh each time.
    public static func loudness(_ lines: [LyricLine]) -> [LyricLine] {
        let all = lines.flatMap { $0.words + $0.backing }
        // Lyrics written all in capitals are not shouting.
        let worded = all.filter { letters($0.text).count >= 2 }
        let caps = worded.filter { isCapitals($0.text) }.count
        let shouting = Double(caps) <= 0.3 * Double(worded.count)
        // The chorus, by the rule the beat uses.
        var seen: [String: Int] = [:]
        let keys = lines.map { Rhythm.key($0.text) }
        for k in keys where Rhythm.isPhrase(k) { seen[k, default: 0] += 1 }

        return lines.enumerated().map { i, line in
            var l = line
            let chorus = (seen[keys[i]] ?? 0) >= 2
            let exclaims = bare(line.text).hasSuffix("!")
            func size(_ w: LyricWord) -> LyricWord {
                var w = w
                var s = 1.0
                if chorus { s += 0.12 }
                if exclaims { s += 0.06 }
                if shouting, isShout(w.text) { s += 0.18 }
                if bare(w.text).hasSuffix("!") { s += 0.12 }
                if stretched(w.text) { s += 0.15 }
                if w.guessed != true { s += 0.2 * held(for: w) }
                w.loud = min(s, loudest)
                return w
            }
            l.words = l.words.map(size)
            l.backing = l.backing.map(size)
            return l
        }
    }

    /// How long a note is held by its timing, 0 … 1: from 0.6 s, fully by 1.8 s.
    static func held(for w: LyricWord) -> Double {
        LyricStage.smooth(((w.end ?? w.time) - w.time - 0.6) / 1.2)
    }

    static func letters(_ s: String) -> String { String(s.filter(\.isLetter)) }

    /// The word without quotes or brackets round it.
    static func bare(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’()[] "))
    }

    static func isCapitals(_ s: String) -> Bool {
        let l = letters(s)
        return l.count >= 2 && l == l.uppercased() && l != l.lowercased()
    }

    /// A shouted word: in capitals and sounded out. Letters standing for a name ("NYC", "D.J.") are not.
    static func isShout(_ s: String) -> Bool {
        guard isCapitals(s) else { return false }
        let l = letters(s).lowercased()
        let dotted = s.contains { $0 == "." } && bare(s).dropLast().contains(".")
        return !dotted && (l.contains { "aeiou".contains($0) } || l.hasSuffix("y"))
    }

    /// A letter written three or more times running: a note drawn out ("sooo", "yeahhh").
    static func stretched(_ s: String) -> Bool {
        var run = 1, last: Character? = nil
        // A Japanese or Korean character is a whole syllable: three of them are sung, not one held.
        for ch in s.lowercased() where ch.isLetter && ![.kana, .han, .hangul].contains(Writing.kind(ch)) {
            run = ch == last ? run + 1 : 1
            if run >= 3 { return true }
            last = ch
        }
        return false
    }

    // MARK: Second voice

    /// Splits the bracketed words of each line into its `backing`, and folds a line all in brackets
    /// (or one sung at the same moment) into the line before it. Takes timed lines (`LRC.timed`).
    public static func split(_ lines: [LyricLine]) -> [LyricLine] {
        var out: [LyricLine] = []
        for (n, raw) in lines.enumerated() {
            let l = splitLine(raw)
            if let p = out.last {
                let k = out.count - 1
                let atOnce = l.time - p.time <= together
                if atOnce, p.words.isEmpty, !l.words.isEmpty {
                    // A second voice stamped with the main line, written first: the main line leads.
                    out[k] = joined(l, adding: p.backing)
                    continue
                }
                // A line all in brackets stamped with the line after it is sung with that one (which
                // takes it in, above), not as an answer to the line before.
                let withNext = l.words.isEmpty && n + 1 < lines.count && lines[n + 1].time - l.time <= together
                    && !splitLine(lines[n + 1]).words.isEmpty
                let answers = l.words.isEmpty && !withNext && l.time - LyricStage.saidEnd(p) <= attachWithin
                    && p.backing.count + l.backing.count <= mostBacking
                if !p.words.isEmpty, atOnce || answers {
                    out[k] = joined(p, adding: l.words + l.backing, end: l.end)
                    continue
                }
            }
            out.append(l)
        }
        return out
    }

    /// `line` with more second-voice words (kept in the order they are sung).
    static func joined(_ line: LyricLine, adding words: [LyricWord], end: Double? = nil) -> LyricLine {
        var l = line
        l.backing = inOrder(l.backing + words)
        if let e = end { l.end = max(l.end ?? e, e) }
        return l
    }

    /// Words in the order they are sung; words at the same moment keep their written order.
    static func inOrder(_ words: [LyricWord]) -> [LyricWord] {
        words.enumerated()
            .sorted { $0.element.time != $1.element.time ? $0.element.time < $1.element.time : $0.offset < $1.offset }
            .map(\.element)
    }

    /// One line's words cut at its brackets. A line with no brackets comes back as it is.
    static func splitLine(_ line: LyricLine) -> LyricLine {
        guard line.text.contains(where: { opens($0) || closes($0) })
            || line.words.contains(where: { $0.text.contains { opens($0) || closes($0) } }) else { return line }
        var depth = startsInside(line.text) ? 1 : 0
        var main: [LyricWord] = [], backing: [LyricWord] = []
        for (i, w) in line.words.enumerated() {
            // Runs of letters in one voice; brackets themselves are dropped.
            var runs: [(text: String, inside: Bool)] = []
            for ch in w.text {
                if opens(ch) { depth += 1; continue }
                if closes(ch) { depth = max(0, depth - 1); continue }
                let inside = depth > 0
                if let last = runs.last, last.inside == inside { runs[runs.count - 1].text.append(ch) }
                else { runs.append((String(ch), inside)) }
            }
            // Punctuation on its own ("," after a bracket) stays with the word beside it.
            var kept: [(text: String, inside: Bool)] = []
            for r in runs {
                if !r.text.contains(where: { $0.isLetter || $0.isNumber }), !kept.isEmpty { kept[kept.count - 1].text += r.text }
                else if let f = kept.first, !f.text.contains(where: { $0.isLetter || $0.isNumber }) {
                    kept[0] = (f.text + r.text, r.inside)
                } else { kept.append(r) }
            }
            kept = kept.filter { !$0.text.isEmpty }
            guard !kept.isEmpty else { continue }
            if kept.count == 1 {
                var p = w; p.text = kept[0].text
                if kept[0].inside { backing.append(p) } else { main.append(p) }
                continue
            }
            // A word with both voices in it ("baby(yeah)"): its time is shared out by letters.
            let next = i + 1 < line.words.count ? line.words[i + 1].time : nil
            let end = w.end ?? next ?? w.time + 0.4
            let total = Double(kept.reduce(0) { $0 + $1.text.count })
            var t = w.time
            for (k, r) in kept.enumerated() {
                let d = (end - w.time) * Double(r.text.count) / total
                let p = LyricWord(text: r.text, time: t, end: t + d, loud: w.loud, guessed: w.guessed,
                                  glued: k + 1 == kept.count ? w.glued : nil)
                if r.inside { backing.append(p) } else { main.append(p) }
                t += d
            }
        }
        var l = line
        l.words = main
        l.backing = inOrder(line.backing + backing)
        l.text = LyricWord.text(main.isEmpty ? l.backing : main)
        return l
    }

    /// Round brackets, also the wide ones Japanese and Chinese are written with.
    private static func opens(_ c: Character) -> Bool { c == "(" || c == "（" }
    private static func closes(_ c: Character) -> Bool { c == ")" || c == "）" }

    /// Whether a line begins inside brackets opened on the line before: a `)` comes before any `(`.
    static func startsInside(_ text: String) -> Bool {
        var depth = 0
        for ch in text {
            if opens(ch) { depth += 1 } else if closes(ch) { if depth == 0 { return true }; depth -= 1 }
        }
        return false
    }
}

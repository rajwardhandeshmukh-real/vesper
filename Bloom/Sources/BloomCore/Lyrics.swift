import Foundation

/// One sung word and when it starts (and, if known, ends).
public struct LyricWord: Codable, Equatable, Hashable {
    public var text: String
    public var time: Double
    public var end: Double?
    /// How loud it is guessed to be sung, as a size: 1 normal … 1.32 (see `Voices.loudness`). Nil: 1.
    public var loud: Double?
    /// True when its timing is estimated from the line (`LRC.timed`), not given by the lyrics service.
    public var guessed: Bool?
    /// True when the next word follows with no space between (Japanese, Chinese, Thai).
    public var glued: Bool?
    public init(text: String, time: Double, end: Double? = nil, loud: Double? = nil, guessed: Bool? = nil,
                glued: Bool? = nil) {
        self.text = text; self.time = time; self.end = end; self.loud = loud; self.guessed = guessed; self.glued = glued
    }

    /// Words as one text, spaced as their language is.
    static func text(_ words: [LyricWord]) -> String {
        words.enumerated().map { $0.offset + 1 < words.count && $0.element.glued != true ? $0.element.text + " " : $0.element.text }
            .joined()
    }

    /// How big it is drawn, against a normal word.
    public var size: Double { loud ?? 1 }

    /// How much it is a held note, 0 … 1: spelt drawn out ("sooo"), or really timed as sung for 0.6 s
    /// or more (fully by 1.8 s). An estimated timing says nothing about how long a note is held.
    public var held: Double { Voices.stretched(text) ? 1 : guessed == true ? 0 : Voices.held(for: self) }
}

public struct LyricLine: Codable, Equatable, Hashable {
    public var time: Double
    public var text: String
    public var end: Double?
    /// Word timings. Real ones when the lyrics service has them; otherwise estimated.
    public var words: [LyricWord]
    /// A second voice singing over this line (the words written in brackets), drawn smaller under it.
    /// Empty in lyrics as they are fetched; filled in on the lines prepared for showing (`Voices`).
    public var backing: [LyricWord]

    public init(time: Double, text: String, end: Double? = nil, words: [LyricWord] = [], backing: [LyricWord] = []) {
        self.time = time; self.text = text; self.end = end; self.words = words; self.backing = backing
    }

    enum CodingKeys: String, CodingKey { case time, text, end, words, backing }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        time = try c.decode(Double.self, forKey: .time)
        text = try c.decode(String.self, forKey: .text)
        end = try c.decodeIfPresent(Double.self, forKey: .end)
        words = try c.decodeIfPresent([LyricWord].self, forKey: .words) ?? []
        backing = try c.decodeIfPresent([LyricWord].self, forKey: .backing) ?? []
    }
}

public enum LRC {
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
    /// The time of one word, inside a line: `[00:10.00]<00:10.00>Light <00:10.40>me`.
    private static let wordStamp = try! NSRegularExpression(pattern: #"<(\d+):(\d+(?:[.:]\d+)?)>"#)
    /// `[offset:+500]`: everything is sung half a second sooner than it is stamped.
    private static let offsetTag = try! NSRegularExpression(pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#, options: .caseInsensitive)

    private static func seconds(_ m: NSTextCheckingResult, in s: NSString) -> Double {
        let min = Double(s.substring(with: m.range(at: 1))) ?? 0
        let sec = Double(s.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
        return min * 60 + sec
    }

    /// A line's words when each has its own time; the text without those times either way.
    /// `start`: when the line itself is stamped, for words before the first that has a time.
    private static func worded(_ body: String, start: Double) -> (text: String, words: [LyricWord]) {
        let ns = body as NSString
        let m = wordStamp.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard !m.isEmpty else { return (body, []) }
        var pieces: [LyricWord] = []
        let before = ns.substring(to: m[0].range.location), glued = before.last?.isWhitespace == false
        let early = before.split(whereSeparator: \.isWhitespace), first = max(seconds(m[0], in: ns), start)
        for (k, w) in early.enumerated() {
            let each = (first - start) / Double(early.count)
            pieces.append(LyricWord(text: w + (glued && k + 1 == early.count ? "" : " "),
                                    time: start + each * Double(k), end: start + each * Double(k + 1)))
        }
        for (k, x) in m.enumerated() {
            let from = x.range.location + x.range.length
            let to = k + 1 < m.count ? m[k + 1].range.location : ns.length
            let end = k + 1 < m.count ? seconds(m[k + 1], in: ns) : nil
            let text = ns.substring(with: NSRange(location: from, length: to - from))
            if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                pieces.append(LyricWord(text: text, time: seconds(x, in: ns), end: end))
            }
        }
        let text = wordStamp.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (text, LyricsFile.fitted(LyricsFile.joinSyllables(pieces), to: text))
    }

    /// Parses synced `.lrc` text. Lines with several timestamps appear once per stamp.
    public static func parse(_ text: String) -> [LyricLine] {
        var out: [LyricLine] = []
        let all = text as NSString
        let offset = offsetTag.firstMatch(in: text, range: NSRange(location: 0, length: all.length))
            .flatMap { Double(all.substring(with: $0.range(at: 1))) } ?? 0
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = stamp.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let body = ns.substring(from: last.range.location + last.range.length)
                .trimmingCharacters(in: .whitespaces)
            let (words, timed) = worded(body, start: seconds(matches[0], in: ns))
            for m in matches {
                let t = max(seconds(m, in: ns) - offset / 1000, 0)
                // A line sung again at another stamp: its words' times belong to the first.
                let own = matches.count > 1 ? [] : timed.map { w -> LyricWord in
                    var w = w
                    w.time = max(w.time - offset / 1000, 0); w.end = w.end.map { max($0 - offset / 1000, 0) }
                    return w
                }
                out.append(LyricLine(time: t, text: words, words: own))
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    /// Unsynced lyrics: spread the lines evenly over the song.
    public static func plain(_ text: String, duration: Double) -> [LyricLine] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !LyricTidy.isMarker($0) }
        guard !lines.isEmpty else { return [] }
        let length = duration > 0 ? duration : 210            // not known: a typical song
        let start = length * 0.08, span = length * 0.84
        return lines.enumerated().map { i, t in
            LyricLine(time: start + span * Double(i) / Double(lines.count), text: t)
        }
    }

    /// The line playing at `time`, or nil before the first line.
    public static func index(at time: Double, in lines: [LyricLine]) -> Int? {
        var lo = 0, hi = lines.count - 1, found: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= time { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return found
    }

    /// The next line sung after line `i`: one stamped at (nearly) the same moment is another voice
    /// singing over it, not the end of it.
    private static func next(_ i: Int, in lines: [LyricLine]) -> Double {
        lines[(i + 1)...].first { $0.time > lines[i].time + Voices.together }?.time ?? lines[i].time + 6
    }

    /// How fast a song is sung, in seconds a syllable, from how closely its lines follow one another:
    /// in a song's tighter lines the singing fills most of the time there is. (Checked against 26 songs in
    /// 13 languages with word timing: words guessed this way fall about a sixth nearer than at one pace for
    /// every song, and in fast songs they no longer run late.)
    static func pace(_ lines: [LyricLine]) -> Double {
        let each = lines.indices.compactMap { i -> Double? in
            let s = Writing.words(lines[i].text).reduce(0) { $0 + Writing.syllables($1.text) }
            let gap = next(i, in: lines) - lines[i].time
            return s >= 4 && i + 1 < lines.count ? gap / s : nil
        }.sorted()
        guard each.count >= 6 else { return 0.24 }
        return min(max(each[Int(Double(each.count) * 0.4)] * 0.8, 0.09), 0.36)
    }

    /// Gives every line word timings: keeps real ones, estimates the rest from the line's syllables at
    /// the pace the song is sung, and fills in each line's end.
    public static func timed(_ lines: [LyricLine]) -> [LyricLine] {
        // Only lines with words: "♪" and blank lines are the music on its own.
        var out = lines.filter { $0.text.contains { $0.isLetter || $0.isNumber } }
        let pace = out.contains { $0.words.isEmpty } ? pace(out) : 0
        for i in out.indices {
            let next = next(i, in: out)
            var line = out[i]
            if line.words.isEmpty {
                let parts = Writing.words(line.text)
                let syllables = parts.map { Writing.syllables($0.text) }
                let span = max(min((next - line.time) * 0.8, syllables.reduce(0, +) * pace), 0.3)
                let weights = syllables.map { $0 + 0.6 }
                let total = weights.reduce(0, +)
                var t = line.time
                line.words = zip(parts, weights).map { w, wt in
                    defer { t += span * wt / total }
                    return LyricWord(text: w.text, time: t, end: t + span * wt / total, guessed: true, glued: w.glued ? true : nil)
                }
            } else {
                line.words = line.words.flatMap(Writing.split)
            }
            if line.end == nil {
                let lastWord = line.words.last.map { $0.end ?? ($0.time + 0.6) } ?? line.time + 2
                line.end = min(max(lastWord, line.time + 0.5), next)
            }
            out[i] = line
        }
        return out
    }
}

/// LRCLIB's `lyricsfile` (a small YAML document) with real per-word timing.
public enum LyricsFile {
    public static func parse(_ yaml: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var inLines = false
        var lineIndent = -1
        var inWords = false
        for raw in yaml.components(separatedBy: .newlines) {
            let indent = raw.prefix(while: { $0 == " " }).count
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            if indent == 0 && !t.hasPrefix("-") {
                inLines = t.hasPrefix("lines:")
                continue
            }
            guard inLines else { continue }
            if t.hasPrefix("- ") {
                if lineIndent < 0 { lineIndent = indent }
                let body = String(t.dropFirst(2))
                if indent == lineIndent {
                    lines.append(LyricLine(time: 0, text: ""))
                    inWords = false
                    apply(body, toLine: &lines, word: false)
                } else if !lines.isEmpty {
                    lines[lines.count - 1].words.append(LyricWord(text: "", time: 0))
                    apply(body, toLine: &lines, word: true)
                }
                continue
            }
            guard !lines.isEmpty else { continue }
            if t.hasPrefix("words:") { inWords = true; continue }
            apply(t, toLine: &lines, word: inWords && indent > lineIndent + 2)
        }
        return lines.compactMap { l in
            var l = l
            l.text = l.text.trimmingCharacters(in: .whitespaces)
            l.words = fitted(joinSyllables(l.words), to: l.text)
            return l.text.isEmpty ? nil : l
        }.sorted { $0.time < $1.time }
    }

    /// Words trimmed and matched up with the line they belong to: pieces the line writes as one word are
    /// joined, and pieces of a language with no spaces are marked as following one another directly.
    static func fitted(_ words: [LyricWord], to line: String) -> [LyricWord] {
        let trimmed = words.compactMap { w -> LyricWord? in
            var w = w
            w.text = w.text.trimmingCharacters(in: .whitespaces)
            return w.text.isEmpty ? nil : w
        }
        var out: [LyricWord] = [], from = line.startIndex
        for w in trimmed {
            guard let r = line.range(of: w.text, range: from..<line.endIndex) else { return trimmed }     // they don't match up
            let apart = out.isEmpty || line[from..<r.lowerBound].contains(where: \.isWhitespace)
            from = r.upperBound
            guard !apart, let last = out.last, let a = last.text.last, let b = w.text.first else { out.append(w); continue }
            if Writing.unspaced(a) || Writing.unspaced(b) {
                out[out.count - 1].glued = true
                out.append(w)
            } else {
                out[out.count - 1].text += w.text
                out[out.count - 1].end = w.end
            }
        }
        return out
    }

    /// LRCLIB times syllables: "e" + "nough " is one word, because only a word's last piece ends in a space.
    /// Join those pieces (first start, last end). Files that never use trailing spaces are left alone.
    static func joinSyllables(_ pieces: [LyricWord]) -> [LyricWord] {
        guard pieces.contains(where: { $0.text.last?.isWhitespace == true }) else { return pieces }
        var out: [LyricWord] = []
        var open: LyricWord? = nil
        for p in pieces {
            if var o = open {
                o.text += p.text
                o.end = p.end
                open = o
            } else {
                open = p
            }
            if p.text.last?.isWhitespace == true { out.append(open!); open = nil }
        }
        if let o = open { out.append(o) }
        return out
    }

    private static func apply(_ field: String, toLine lines: inout [LyricLine], word: Bool) {
        guard let colon = field.firstIndex(of: ":") else { return }
        let key = field[..<colon].trimmingCharacters(in: .whitespaces)
        let value = scalar(String(field[field.index(after: colon)...]))
        let n = lines.count - 1
        if word {
            guard !lines[n].words.isEmpty else { return }
            let w = lines[n].words.count - 1
            switch key {
            case "text": lines[n].words[w].text = value
            case "start_ms": lines[n].words[w].time = (Double(value) ?? 0) / 1000
            case "end_ms": lines[n].words[w].end = Double(value).map { $0 / 1000 }
            default: break
            }
        } else {
            switch key {
            case "text": lines[n].text = value
            case "start_ms": lines[n].time = (Double(value) ?? 0) / 1000
            case "end_ms": lines[n].end = Double(value).map { $0 / 1000 }
            default: break
            }
        }
    }

    /// A YAML scalar: 'single quoted' ('' is a quote), "double quoted" (with \ escapes) or plain.
    static func scalar(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") {
            return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            // By scalar, not character: an escape can sit next to a combining mark.
            var out = String.UnicodeScalarView()
            var rest = s.dropFirst().dropLast().unicodeScalars[...]
            while let ch = rest.popFirst() {
                guard ch == "\\", let e = rest.popFirst() else { out.append(ch); continue }
                switch e {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "x", "u", "U":                                  // a character by its number
                    let n = e == "x" ? 2 : e == "u" ? 4 : 8
                    if let v = UInt32(String(rest.prefix(n)), radix: 16), let c = Unicode.Scalar(v), rest.count >= n {
                        out.append(c); rest = rest.dropFirst(n)
                    } else { out.append(e) }
                default: out.append(e)
                }
            }
            return String(out)
        }
        return s
    }
}

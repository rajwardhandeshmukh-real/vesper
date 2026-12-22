import Foundation

/// LRCLIB often has several uploads of a song's timed lyrics, and some are careless: seconds late, or
/// missing lines. (For "Runaway" its exact match ran 3 s late and left out the whole opening, while
/// other uploads agreed with each other to a tenth of a second.) An upload can also hold two timings: the
/// lines as someone tapped them in, and every word as a program matched it to a recording, which can be
/// seconds out. (For "oh yeah?" the program's first line came 1.5 s late, another 7 s, in most uploads.)
/// So Vesper looks at them all and takes the timing that people and the program agree on; of those
/// uploads, the most complete; and of those, one with word-by-word timing if there is one.
public enum LyricPick {
    public struct Candidate: Equatable {
        public var lines: [LyricLine]
        /// The length of the recording it was timed to, when the upload says.
        public var duration: Double?
        /// Its lines were timed by the program that times words, not by a person.
        public var byProgram: Bool
        public init(lines: [LyricLine], duration: Double?, byProgram: Bool = false) {
            self.lines = lines; self.duration = duration; self.byProgram = byProgram
        }

        /// What one upload has to offer: lines timed by a person (`synced`), lines and words timed by the
        /// program (`file`), or both. The person's lines get the program's words where the two agree on
        /// when the line is sung; where they don't, the program has lost its place.
        public static func from(synced: [LyricLine], file: [LyricLine], duration: Double?) -> [Candidate] {
            let program = file.count > 2 && file.contains { !$0.words.isEmpty }
                ? [Candidate(lines: file, duration: duration, byProgram: true)] : []
            guard !synced.isEmpty else { return program }
            guard !program.isEmpty else { return [Candidate(lines: synced, duration: duration)] }
            let pairs = LyricPick.matched(synced, file)
            let near = pairs.filter { abs(synced[$0.0].time - file[$0.1].time) <= 0.1 }.count
            // The very same times: the lines were taken from the program's (or it was held to them).
            if Double(near) >= 0.9 * Double(max(pairs.count, 1)), Double(pairs.count) >= 0.8 * Double(file.count) {
                return program
            }
            var lines = synced
            for (i, j) in pairs where abs(synced[i].time - file[j].time) <= LyricPick.sameLine && lines[i].words.isEmpty {
                lines[i].words = file[j].words
                lines[i].end = file[j].end
            }
            return [Candidate(lines: lines, duration: duration)] + program
        }
    }
    /// Two timings of a line this close mean the same moment, give or take a tap.
    static let sameLine = 0.35

    /// Two uploads agree when at least this share of the lines they have in common start within
    /// `close` seconds of each other. (Careful uploads of "Runaway" agreed on 90–100% of lines;
    /// the careless one on under a third.)
    static let close = 0.5, agreeing = 0.7
    /// An upload timed to a recording this much longer or shorter is another version of the song.
    static let otherVersion = 4.0
    /// Uploads with this share of the most complete one's words count as just as complete.
    static let asComplete = 0.95
    /// A side with less than this share of another's words can't beat it by keeping better time.
    static let mostOfIt = 0.8

    /// Uploads that differ from each other by no more than this on most lines (`copied`) came from one
    /// another, whatever constant shift was added. (Two people tapping along to a song are 0.1 s and more
    /// apart; the copies that made "oh yeah?" come 1.5 s late were 0.03 s apart.)
    static let hair = 0.06, copied = 0.6
    /// A side whose repeats come round this much more evenly (seconds, and as a share of the other's
    /// unevenness) is the one timed to the music, if the other is worse than `byHand`: people tapping along
    /// carefully are that uneven themselves.
    static let steadier = (by: 0.1, share: 0.6, byHand: 0.2)
    /// A timing sent in by this many times more people than another is more likely right; it takes three
    /// times the difference in evenness to speak against it.
    static let manyMore = 4

    /// The best of the uploads, in the order LRCLIB gave them (its exact match first), for a song of
    /// `duration` seconds (0: not known). Nil when none has a timed line with words in it.
    public static func best(_ all: [Candidate], duration: Double, title: String = "", artist: String = "") -> Candidate? {
        var c = all.map { c in
            var c = c
            c.lines = LyricTidy.clean(c.lines, title: title, artist: artist)
            return Info(c)
        }.filter { !$0.sung.isEmpty && $0.plausible }
        if duration > 0 {
            let fits = c.filter { i in
                (i.duration.map { abs($0 - duration) <= otherVersion } ?? true) && i.sung.last!.time <= duration + 2
            }
            // None fits: use the version closest in length.
            let nearest = c.compactMap(\.duration).min { abs($0 - duration) < abs($1 - duration) }
            c = !fits.isEmpty ? fits : c.filter { i in nearest.map { n in i.duration.map { abs($0 - n) <= otherVersion } ?? false } ?? true }
        }
        // The same upload, uploaded again, is one voice (keeping a copy with real word timing).
        var unique: [Info] = []
        for i in inOneScript(c, title: title) {
            if let k = unique.firstIndex(where: { $0.signature == i.signature }) {
                let n = unique[k].uploads + i.uploads
                if i.wordTimed && !unique[k].wordTimed { unique[k] = i }
                unique[k].uploads = n
            } else { unique.append(i) }
        }
        guard !unique.isEmpty else { return nil }
        let (chosen, side) = choose(unique)
        let lines = worded(opened(settled(unique, chosen, side), unique, side), from: side.map { unique[$0.upload] })
        return Candidate(lines: lines, duration: unique[chosen].duration, byProgram: unique[chosen].byProgram)
    }

    /// Which of the uploads to use, and those that agree with it, each with the number of its voice: copies
    /// of one upload have one voice between them, and so has everything the program timed.
    static func choose(_ u: [Info]) -> (Int, [(upload: Int, voice: Int)]) {
        // Who agrees with whom, and who was made from whom (each pair once).
        var agrees = u.indices.map { _ in [Int]() }
        var family = Array(u.indices)
        for i in u.indices {
            for j in u.indices where j > i {
                let d = offsets(u[i], u[j])
                if agree(d, u[i], u[j]) { agrees[i].append(j); agrees[j].append(i) }
                if copies(d, u[i], u[j]) {
                    let from = family[j], to = family[i]
                    for k in family.indices where family[k] == from { family[k] = to }
                }
            }
        }
        func side(_ i: Int) -> [Int] { ([i] + agrees[i]).sorted() }
        for i in u.indices where u[i].byProgram { family[i] = -1 }
        // Copies of an upload don't speak for it, however many there are.
        let votes = u.indices.map { i in Set(side(i).map { family[$0] }).count }
        let steady = u.indices.map { i -> Double? in
            let s = side(i).compactMap { u[$0].unevenness }.sorted()
            return s.isEmpty ? nil : s[s.count / 2]
        }
        let words = u.indices.map { i in Double(side(i).map { u[$0].letters }.max() ?? 0) }
        // How many people sent in this side's timing, copies and all: worth something when nothing else
        // tells, and the other side is only people too. (The program's timing is passed on unseen, so how
        // often it was sent in says nothing.)
        let sent = u.indices.map { i in side(i).reduce(0) { $0 + (u[$1].byProgram ? 0 : u[$1].uploads) } }
        let program = u.indices.map { i in side(i).contains { u[$0].byProgram } }
        func popular(_ i: Int, over j: Int) -> Bool { !program[j] && sent[i] >= manyMore * sent[j] }
        /// Whether to take `i`'s side over `j`'s, given first. Repeats that come round evenly tell most,
        /// unless many more agree on the other; then who agrees; then which far more people sent in; then
        /// the more complete side.
        func better(_ i: Int, _ j: Int) -> Bool {
            if let a = steady[i], let b = steady[j], abs(votes[i] - votes[j]) <= 1 {
                if words[i] >= mostOfIt * words[j], isSteadier(a, than: b, by: popular(j, over: i) ? 3 : 1) { return true }
                if words[j] >= mostOfIt * words[i], isSteadier(b, than: a, by: popular(i, over: j) ? 3 : 1) { return false }
            }
            if votes[i] != votes[j] { return votes[i] > votes[j] }
            if popular(i, over: j) { return true }
            if popular(j, over: i) { return false }
            return words[i] * asComplete > words[j]
        }
        var top = 0
        for i in u.indices.dropFirst() where better(i, top) { top = i }
        let group = side(top)

        // The most complete of them; one whose repeats come round clearly more evenly, if there is one.
        let most = Double(group.map { u[$0].letters }.max() ?? 0)
        var best = -1
        for i in group where Double(u[i].letters) >= most * asComplete {
            if best < 0 { best = i }
            else if let a = u[i].unevenness, let b = u[best].unevenness, isSteadier(a, than: b) { best = i }
        }
        return (best, group.map { ($0, family[$0]) })
    }

    static func isSteadier(_ a: Double, than b: Double, by times: Double = 1) -> Bool {
        b > steadier.byHand && b - a > steadier.by * times && a < b * steadier.share
    }

    /// The lines with real word times, from the uploads on its side that have them, wherever those start
    /// the line at the same moment.
    static func worded(_ lines: [LyricLine], from side: [Info]) -> [LyricLine] {
        var lines = lines
        for u in side where u.wordTimed {
            for (i, j) in matched(lines, u.lines) where lines[i].words.isEmpty && !u.lines[j].words.isEmpty {
                let w = u.lines[j]
                guard abs(w.words[0].time - lines[i].time) <= sameLine else { continue }
                lines[i].words = w.words
                lines[i].end = w.end
                lines[i].time = min(lines[i].time, w.words[0].time)
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// The lines with the song's opening put back ("Yeah", well before the first verse), where they leave it
    /// out and most voices on their side have it.
    static func opened(_ lines: [LyricLine], _ u: [Info], _ side: [(upload: Int, voice: Int)]) -> [LyricLine] {
        let sung = lines.filter(Interlude.sung)
        guard let first = sung.first?.time else { return lines }
        let start = sung.prefix(2).map { key($0.text) }.joined(separator: " ")
        var openings: [(voice: Int, lines: [LyricLine])] = []
        for (k, voice) in side {
            // Not a line that is ours too, only timed earlier or cut up differently.
            let ours = Set(matched(lines, u[k].lines).map(\.1))
            let early = u[k].lines.indices.filter {
                let l = u[k].lines[$0], words = key(l.text)
                return Interlude.sung(l) && l.time < first - 1 && !ours.contains($0)
                    && !(l.time > first - 5 && start.contains(words))
            }.map { u[k].lines[$0] }
            if !early.isEmpty { openings.append((voice, early)) }
        }
        let voices = Set(openings.map(\.voice)).count
        guard voices >= 2, 2 * voices > Set(side.map(\.voice)).count else { return lines }
        openings.sort { $0.lines[0].time < $1.lines[0].time }
        return openings[openings.count / 2].lines + lines.filter { Interlude.sung($0) || $0.time >= first }
    }

    /// The chosen upload's lines, put right by the others on its side when there are three voices or more:
    /// moved as a whole if they are all early or late, and one by one where a single line is out.
    static func settled(_ u: [Info], _ chosen: Int, _ side: [(upload: Int, voice: Int)]) -> [LyricLine] {
        let own = u[chosen].lines
        guard Set(side.map(\.voice)).count >= 3 else { return own }
        // What each voice says of each line: the middle of its uploads.
        var said = [[Int: [Double]]](repeating: [:], count: own.count)
        for (k, voice) in side {
            if k == chosen { for i in own.indices { said[i][voice, default: []].append(own[i].time) }; continue }
            for (i, j) in matched(own, u[k].lines) { said[i][voice, default: []].append(u[k].lines[j].time) }
        }
        func middle(_ x: [Double]) -> Double {
            let s = x.sorted()
            return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
        }
        let agreed = said.map { v in v.count >= 3 ? middle(v.values.map(middle)) : nil }
        let off = own.indices.compactMap { i in agreed[i].map { own[i].time - $0 } }
        guard off.count >= 6 else { return own }
        let all = abs(middle(off)) > 0.1 ? middle(off) : 0
        let put = own.indices.map { i -> LyricLine in
            var l = own[i]
            l.time -= all; l.end = l.end.map { $0 - all }
            l.words = l.words.map { var w = $0; w.time -= all; w.end = w.end.map { $0 - all }; return w }
            if let t = agreed[i], abs(l.time - t) > sameLine { l.time = t; l.words = []; l.end = nil }
            return l
        }.sorted { $0.time < $1.time }
        // Only if the repeats still come round as evenly.
        let before = unevenness(own.map(\.time), own.map { key($0.text) }), after = unevenness(put.map(\.time), put.map { key($0.text) })
        if let b = before, let a = after, a > b + 0.03 { return own }
        return put
    }

    /// The uploads in one way of writing the song: Hindi as Hindi or in Latin letters, a Korean song or its
    /// Japanese version. The one its title is in, or else the one most uploads are in. (Lines written
    /// differently can't be matched up, so the two never speak for each other.)
    static func inOneScript(_ all: [Info], title: String) -> [Info] {
        let by = Dictionary(grouping: all, by: \.script)
        /// How many people sent it in: one who sent a person's timing and the program's counts once.
        func sent(_ i: [Info]) -> Int { max(i.filter(\.byProgram).count, i.filter { !$0.byProgram }.count) }
        var named = Writing.script(of: FlowerGenome.cleanTitle(title))
        // A title in Chinese characters alone may be a Japanese song's.
        if named == "han", let kana = by["kana"], sent(kana) >= sent(by["han"] ?? []) { named = "kana" }
        if named != Writing.latin, let own = by[named] { return own }
        return by.max {
            // Level: its own script before Latin letters.
            (sent($0.value), $0.key == Writing.latin ? 0 : 1, $1.key) < (sent($1.value), $1.key == Writing.latin ? 0 : 1, $0.key)
        }?.value ?? []
    }

    /// An upload, with what choosing needs worked out once.
    struct Info {
        let lines: [LyricLine]
        let duration: Double?
        let sung: [LyricLine]
        let keys: [String]
        let letters: Int
        let wordTimed: Bool
        let byProgram: Bool
        /// How many times this very upload was sent in.
        var uploads = 1
        let signature: String
        let script: String
        /// How unevenly the song's repeats come round, in seconds. Nil: too few of them to say.
        let unevenness: Double?
        /// Real timing: lines spread through the song, not all stamped 0:00 or crammed together.
        var plausible: Bool {
            guard sung.count >= 4 else { return true }
            let times = Set(sung.map { Int(($0.time * 10).rounded()) })
            return times.count * 2 >= sung.count && sung.last!.time - sung.first!.time >= 0.3 * Double(sung.count)
        }
        init(_ c: Candidate) {
            lines = c.lines; duration = c.duration
            sung = c.lines.filter(Interlude.sung).sorted { $0.time < $1.time }
            keys = sung.map { LyricPick.key($0.text) }
            letters = sung.reduce(0) { $0 + $1.text.filter { $0.isLetter || $0.isNumber }.count }
            wordTimed = Double(c.lines.filter { !$0.words.isEmpty }.count) > 0.5 * Double(sung.count)
            byProgram = c.byProgram
            signature = zip(sung, keys).map { "\(Int(($0.time * 100).rounded())) \($1)" }.joined(separator: "|")
            script = Writing.script(of: sung.map(\.text).joined())
            unevenness = LyricPick.unevenness(sung.map(\.time), keys)
        }
    }

    /// When part of a song comes again, the music under it is the same, so every line of it comes the same
    /// time later. How far the lines are from doing that (three quarters of them are nearer) shows how
    /// carefully they were timed. Nil: fewer than four lines to go by.
    static func unevenness(_ times: [Double], _ keys: [String]) -> Double? {
        var off: [Double] = []
        for a in keys.indices {
            for b in keys.indices where b > a && keys[a] == keys[b] && !(a > 0 && keys[a - 1] == keys[b - 1]) {
                var n = 0
                while b + n < keys.count && keys[a + n] == keys[b + n] { n += 1 }
                guard n >= 3 else { continue }
                let shift = (0..<n).map { times[b + $0] - times[a + $0] }
                let middle = shift.sorted()[n / 2]
                off += shift.map { abs($0 - middle) }
            }
        }
        guard off.count >= 4 else { return nil }
        return off.sorted()[Int(Double(off.count) * 0.75)]
    }

    /// "Song (Instrumental)", "Song - Karaoke Version": a version with no singing, whatever uploads of
    /// the sung version say.
    public static func isInstrumental(title: String) -> Bool {
        title.range(of: #"[\(\[\-–—][^\)\]]*\b(instrumental|karaoke)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Whether an upload found by its title alone is this song: the title is the same (or stands in brackets
    /// beside it, as in "Bam Yang Gang (밤양갱)"), it is as long to within 2 s, and by the same artist. An
    /// artist whose name is written in another script ("비비", "BIBI") can't be compared, and is taken for
    /// the same with `anyScript`.
    public static func isSong(title: String, artist: String, duration: Double, anyScript: Bool = true,
                              found: (title: String, artist: String, duration: Double?)) -> Bool {
        guard duration > 0, let d = found.duration, abs(d - duration) <= 2 else { return false }
        let ours = key(FlowerGenome.cleanTitle(title)), theirs = key(FlowerGenome.cleanTitle(found.title))
        guard !ours.isEmpty, !theirs.isEmpty,
              ours == theirs || bracketed(found.title).contains(ours) || bracketed(title).contains(theirs) else { return false }
        if Writing.script(of: artist) != Writing.script(of: found.artist) { return anyScript }
        return !artists(artist).isDisjoint(with: artists(found.artist))
    }

    /// What stands in brackets in a title.
    private static func bracketed(_ s: String) -> [String] {
        s.split(whereSeparator: { "([（【［".contains($0) }).dropFirst().compactMap {
            $0.split(whereSeparator: { ")]）】］".contains($0) }).first.map { key(String($0)) }
        }
    }

    /// Everyone named as a song's artist: "The Lanterns & Ada Moss" is "lanterns" and "ada moss".
    static func artists(_ s: String) -> Set<String> {
        let one = s.replacingOccurrences(of: #"\s(feat\.?|ft\.?|featuring|with|and|x|vs\.?)\s"#, with: ",",
                                         options: [.regularExpression, .caseInsensitive])
        let names = one.split(whereSeparator: { ",&、/;+".contains($0) }).map { key(String($0)) } + [key(s)]
        return Set(names.map { $0.hasPrefix("the ") ? String($0.dropFirst(4)) : $0 }.filter { !$0.isEmpty })
    }

    /// A line's words, without case or punctuation, for matching lines between uploads.
    static func key(_ s: String) -> String {
        let k = s.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).joined(separator: " ")
        // Traditional and simplified Chinese are the same words.
        return k.contains { Writing.kind($0) == .han } ? k.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? k : k
    }

    /// Whether two uploads share enough lines to be compared.
    static func comparable(_ d: [Double], _ a: Info, _ b: Info) -> Bool {
        d.count >= max(6, Int(Double(min(a.sung.count, b.sung.count)) * 0.3))
    }

    static func agree(_ d: [Double], _ a: Info, _ b: Info) -> Bool {
        comparable(d, a, b) && Double(d.filter { abs($0) <= close }.count) / Double(d.count) >= agreeing
    }

    /// Whether one was made from the other: nearly every line the same distance apart, to a hair.
    static func copies(_ d: [Double], _ a: Info, _ b: Info) -> Bool {
        guard comparable(d, a, b) else { return false }
        let middle = d.sorted()[d.count / 2]
        return Double(d.filter { abs($0 - middle) <= hair }.count) / Double(d.count) >= copied
    }

    /// How much later `a` has each line the two share.
    static func offsets(_ a: Info, _ b: Info) -> [Double] {
        pairs(a.keys, a.sung.map(\.time), b.keys, b.sung.map(\.time)).map { a.sung[$0].time - b.sung[$1].time }
    }

    /// The lines two uploads share, by their places in each.
    static func matched(_ a: [LyricLine], _ b: [LyricLine]) -> [(Int, Int)] {
        pairs(a.map { key($0.text) }, a.map(\.time), b.map { key($0.text) }, b.map(\.time))
    }

    /// Lines are lined up in order, and only with the same words within 20 s, so a chorus line is matched
    /// with the same chorus, not one a minute away; and of all the ways to match the most lines, the one
    /// nearest in time, so a line sung three times running is matched to the same one of the three.
    private static func pairs(_ a: [String], _ at: [Double], _ b: [String], _ bt: [Double]) -> [(Int, Int)] {
        let n = a.count, m = b.count, w = m + 1
        // The same words as numbers: quicker to compare.
        var number: [String: Int] = [:]
        func numbered(_ k: [String]) -> [Int] { k.map { if let x = number[$0] { return x }; number[$0] = number.count; return number.count - 1 } }
        let x = numbered(a), y = numbered(b)
        func same(_ i: Int, _ j: Int) -> Bool { x[i] == y[j] && !a[i].isEmpty && abs(at[i] - bt[j]) < 20 }
        // What a match is worth: far more than any distance can take from it.
        func worth(_ i: Int, _ j: Int) -> Double { 100_000 - abs(at[i] - bt[j]) }
        // The best match of what is left from each point to the end, then walk it.
        var run = [Double](repeating: 0, count: (n + 1) * w)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                let skip = max(run[(i + 1) * w + j], run[i * w + j + 1])
                run[i * w + j] = same(i, j) ? max(run[(i + 1) * w + j + 1] + worth(i, j), skip) : skip
            }
        }
        var out: [(Int, Int)] = [], i = 0, j = 0
        while i < n && j < m {
            if same(i, j) && run[i * w + j] == run[(i + 1) * w + j + 1] + worth(i, j) {
                out.append((i, j)); i += 1; j += 1
            } else if run[(i + 1) * w + j] >= run[i * w + j + 1] { i += 1 } else { j += 1 }
        }
        return out
    }
}

import Foundation

/// LRCLIB often has several uploads of a song's timed lyrics, and some are careless: seconds late, or
/// missing lines. (For "Runaway" its exact match ran 3 s late and left out the whole opening, while
/// other uploads agreed with each other to a tenth of a second.) So Vesper looks at them all and takes
/// the timing the careful ones agree on; of those, the most complete; and of those, one with real
/// word-by-word timing if there is one.
public enum LyricPick {
    public struct Candidate: Equatable {
        public var lines: [LyricLine]
        /// The length of the recording it was timed to, when the upload says.
        public var duration: Double?
        public init(lines: [LyricLine], duration: Double?) { self.lines = lines; self.duration = duration }
    }

    /// Two uploads agree when at least this share of the lines they have in common start within
    /// `close` seconds of each other. (Careful uploads of "Runaway" agreed on 90–100% of lines;
    /// the careless one on under a third.)
    static let close = 0.5, agreeing = 0.7
    /// An upload timed to a recording this much longer or shorter is another version of the song.
    static let otherVersion = 4.0
    /// Uploads with this share of the most complete one's words count as just as complete.
    static let asComplete = 0.97

    /// The best of the uploads, in the order LRCLIB gave them (its exact match first), for a song of
    /// `duration` seconds (0: not known). Nil when none has a timed line with words in it.
    public static func best(_ all: [Candidate], duration: Double) -> Candidate? {
        var c = all.map(Info.init).filter { !$0.sung.isEmpty && $0.plausible }
        if duration > 0 {
            let fits = c.filter { i in
                (i.duration.map { abs($0 - duration) <= otherVersion } ?? true) && i.sung.last!.time <= duration + 2
            }
            // None fits: use what there is, closest in length first.
            c = fits.isEmpty ? c.enumerated().sorted {
                let a = abs(($0.element.duration ?? duration) - duration), b = abs(($1.element.duration ?? duration) - duration)
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element) : fits
        }
        // The same upload, uploaded again, is one voice (keeping a copy with real word timing).
        var unique: [Info] = []
        for i in c {
            if let k = unique.firstIndex(where: { $0.signature == i.signature }) {
                if i.wordTimed && !unique[k].wordTimed { unique[k] = i }
            } else { unique.append(i) }
        }
        guard !unique.isEmpty else { return nil }

        // Who agrees with whom (each pair once).
        var agrees = unique.indices.map { _ in [Int]() }
        for i in unique.indices {
            for j in unique.indices where j > i && agree(unique[i], unique[j]) { agrees[i].append(j); agrees[j].append(i) }
        }
        // The upload most others agree with, and those that agree with it. On a tie, the side with the
        // more complete upload (one side may have left out lines), then the one LRCLIB gave first.
        func side(_ i: Int) -> [Int] { ([i] + agrees[i]).sorted() }
        func words(_ g: [Int]) -> Int { g.map { unique[$0].letters }.max() ?? 0 }
        var top = 0
        for i in unique.indices.dropFirst() {
            if agrees[i].count != agrees[top].count {
                if agrees[i].count > agrees[top].count { top = i }
            } else if Double(words(side(i))) * asComplete > Double(words(side(top))) {
                top = i
            }
        }
        let group = agrees[top].isEmpty ? Array(unique.indices) : side(top)

        // The most complete of them, with real word timing if one is just as complete.
        let most = Double(group.map { unique[$0].letters }.max() ?? 0)
        let full = group.filter { Double(unique[$0].letters) >= most * asComplete }
        let chosen = full.first { unique[$0].wordTimed } ?? full[0]
        return Candidate(lines: unique[chosen].lines, duration: unique[chosen].duration)
    }

    /// An upload, with what choosing needs worked out once.
    struct Info {
        let lines: [LyricLine]
        let duration: Double?
        let sung: [LyricLine]
        let keys: [String]
        let letters: Int
        let wordTimed: Bool
        let signature: String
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
            wordTimed = c.lines.contains { !$0.words.isEmpty }
            signature = zip(sung, keys).map { "\(Int(($0.time * 100).rounded())) \($1)" }.joined(separator: "|")
        }
    }

    /// "Song (Instrumental)", "Song - Karaoke Version": a version with no singing, whatever uploads of
    /// the sung version say.
    public static func isInstrumental(title: String) -> Bool {
        title.range(of: #"[\(\[\-–—][^\)\]]*\b(instrumental|karaoke)\b"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A line's words, without case or punctuation, for matching lines between uploads.
    static func key(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).joined(separator: " ")
    }

    static func agree(_ a: Info, _ b: Info) -> Bool {
        let d = offsets(a, b)
        let need = max(6, Int(Double(min(a.sung.count, b.sung.count)) * 0.3))
        guard d.count >= need else { return false }
        return Double(d.filter { abs($0) <= close }.count) / Double(d.count) >= agreeing
    }

    /// How much later `a` has each line the two share. Lines are lined up in order, and only with the
    /// same words within 20 s, so a chorus line is matched with the same chorus, not one a minute away.
    static func offsets(_ a: Info, _ b: Info) -> [Double] {
        let n = a.sung.count, m = b.sung.count, w = m + 1
        func same(_ i: Int, _ j: Int) -> Bool {
            a.keys[i] == b.keys[j] && abs(a.sung[i].time - b.sung[j].time) < 20
        }
        // Longest run of shared lines in order (from each point to the end), then walk it.
        var run = [Int](repeating: 0, count: (n + 1) * w)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                run[i * w + j] = same(i, j) ? run[(i + 1) * w + j + 1] + 1 : max(run[(i + 1) * w + j], run[i * w + j + 1])
            }
        }
        var out: [Double] = [], i = 0, j = 0
        while i < n && j < m {
            if same(i, j) && run[i * w + j] == run[(i + 1) * w + j + 1] + 1 {
                out.append(a.sung[i].time - b.sung[j].time); i += 1; j += 1
            } else if run[(i + 1) * w + j] >= run[i * w + j + 1] { i += 1 } else { j += 1 }
        }
        return out
    }
}

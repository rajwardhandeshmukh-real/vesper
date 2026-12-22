import Foundation
import NaturalLanguage
import os

/// How a language is written, as far as singing it needs: where its words begin (Japanese, Chinese and
/// Thai leave no spaces), about how many syllables a word has, and which way it reads.
public enum Writing {
    enum Kind { case han, kana, hangul, southeast, indic, arabic, hebrew, alphabet, digit, other }

    static func kind(_ c: Character) -> Kind {
        guard let v = c.unicodeScalars.first?.value else { return .other }
        switch v {
        case 0x3005, 0x3006, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: return .han
        case 0x3041...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return .kana
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: return .hangul
        case 0x0E00...0x0FFF, 0x1000...0x109F, 0x1780...0x17FF: return .southeast      // Thai, Lao, Khmer, Burmese
        case 0x0900...0x0DFF: return .indic
        case 0x0600...0x07BF, 0x0860...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: return .arabic
        case 0x0590...0x05FF, 0xFB1D...0xFB4F: return .hebrew
        default: return c.isLetter ? .alphabet : c.isNumber ? .digit : .other
        }
    }

    /// Written with no spaces between words.
    static func unspaced(_ c: Character) -> Bool {
        switch kind(c) { case .han, .kana, .southeast: return true; default: return false }
    }
    static func unspaced(_ s: String) -> Bool { s.contains(where: unspaced) }

    /// Reads right to left (by its first letter, as text layout decides it).
    static func rightToLeft(_ s: String) -> Bool {
        for c in s {
            switch kind(c) {
            case .arabic, .hebrew: return true
            case .digit, .other: continue
            default: return false
            }
        }
        return false
    }

    /// Letters that join to the ones beside them (Arabic, or under a headline as in Hindi) or stack up
    /// (Kannada, Sinhala, Burmese, Khmer), so a word can't be pulled apart and drawn letter by letter.
    static func joined(_ s: String) -> Bool {
        s.contains { c in
            switch c.unicodeScalars.first?.value ?? 0 {
            case 0x0900...0x0A7F, 0x0C80...0x0CFF, 0x0D80...0x0DFF, 0x1000...0x109F, 0x1780...0x17FF: return true
            default: return kind(c) == .arabic
            }
        }
    }

    /// How wide text is, in letters of an alphabet: a Chinese or Japanese character takes two.
    static func width(_ s: String) -> Int {
        s.reduce(0) { n, c in
            switch kind(c) { case .han, .kana, .hangul: return n + 2; default: return n + 1 }
        }
    }

    // MARK: Which script a song is in

    /// The script most of a text is in. Japanese mixes kana with Chinese characters, so any real
    /// share of kana makes it Japanese.
    static func script(of s: String) -> String {
        var count: [String: Int] = [:]
        for c in s {
            let name: String
            switch kind(c) {
            case .han: name = "han"
            case .kana: name = "kana"
            case .hangul: name = "hangul"
            case .arabic: name = "arabic"
            case .hebrew: name = "hebrew"
            case .indic, .southeast: name = "\((c.unicodeScalars.first?.value ?? 0) >> 7)"      // each its own block
            case .alphabet: name = (c.unicodeScalars.first?.value ?? 0) < 0x250 || (0x1E00...0x1EFF).contains(c.unicodeScalars.first?.value ?? 0) ? latin : "alphabet"
            case .digit, .other: continue
            }
            // A Chinese or Korean character is a syllable: as much as three letters.
            count[name, default: 0] += name == "han" || name == "kana" || name == "hangul" ? 3 : 1
        }
        let all = count.values.reduce(0, +)
        if let k = count["kana"], Double(k) > 0.05 * Double(all) { return "kana" }
        return count.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? latin
    }
    static let latin = "latin"

    // MARK: Words

    /// A line's words as sung, each with whether the next follows with no space between.
    static func words(_ line: String) -> [(text: String, glued: Bool)] {
        line.split(whereSeparator: \.isWhitespace).flatMap { part -> [(String, Bool)] in
            let p = pieces(String(part))
            return p.enumerated().map { ($0.element, $0.offset + 1 < p.count) }
        }
    }

    /// A run of text without spaces cut into its words. Marks stay with the word they belong to: an
    /// opening one with the word after it, any other with the word before.
    static func pieces(_ s: String) -> [String] {
        guard s.count > 1, unspaced(s) else { return [s] }
        var starts: [String.Index] = []
        for r in tokenizer.withLock({ t -> [Range<String.Index>] in
            t.words.string = s
            return t.words.tokens(for: s.startIndex..<s.endIndex)
        }) {
            var i = r.lowerBound
            while i > s.startIndex, opening.contains(s[s.index(before: i)]) { i = s.index(before: i) }
            starts.append(i)
        }
        guard starts.count > 1 else { return [s] }
        starts[0] = s.startIndex
        starts = starts.enumerated().filter { $0.offset == 0 || $0.element > starts[$0.offset - 1] }.map(\.element)
        return starts.indices.map { k in
            String(s[starts[k]..<(k + 1 < starts.count ? starts[k + 1] : s.endIndex)])
        }.filter { !$0.isEmpty }
    }
    /// One for all lines: making it takes far longer than using it.
    private struct Tokenizer: @unchecked Sendable { let words = NLTokenizer(unit: .word) }
    private static let tokenizer = OSAllocatedUnfairLock(initialState: Tokenizer())
    private static let opening: Set<Character> = ["(", "（", "「", "『", "《", "〈", "【", "“", "‘", "\"", "["]

    /// Words that hold several words of an unspaced language, cut up; each gets its share of the time.
    static func split(_ w: LyricWord) -> [LyricWord] {
        let p = pieces(w.text)
        guard p.count > 1, let end = w.end, end > w.time else { return [w] }
        let parts = p.map { syllables($0) }
        let total = parts.reduce(0, +)
        var t = w.time
        return p.indices.map { k in
            let d = (end - w.time) * parts[k] / total
            defer { t += d }
            var out = w
            out.text = p[k]; out.time = t; out.end = k + 1 < p.count ? t + d : end
            out.glued = k + 1 < p.count ? true : w.glued
            return out
        }
    }

    // MARK: Syllables

    /// About how many syllables a word is sung with (never less than one).
    static func syllables(_ word: String) -> Double {
        var n = 0.0, letters = 0.0, groups = 0.0, inVowel = false
        for c in word {
            let k = kind(c)
            switch k {
            case .kana: n += small.contains(c) ? 0 : 1
            case .han: n += 1.3                       // one in Chinese, often two in Japanese
            case .hangul: n += 1
            case .southeast: n += 0.45                // consonants and vowels each stand alone
            case .indic: n += 0.8                     // a last short vowel is often not sung
            case .arabic, .hebrew: n += 0.45          // short vowels are not written
            case .digit: n += 1.2
            case .alphabet:
                letters += 1
                let b = String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                let v = b.first.map(vowels.contains) ?? false
                if v, !inVowel { groups += 1 }
                inVowel = v
            case .other: break
            }
            if k != .alphabet { inVowel = false }
        }
        if letters > 0 { n += groups > 0 ? groups : max(letters / 2.2, 1) }
        return max(n, 1)
    }
    /// Ends in an e that English doesn't sing: "take", "times", "loved". (Not "little".) Whether a word is
    /// English can't be told from it alone, so this only says that it may be a syllable shorter.
    static func silentEnd(_ word: String) -> Bool {
        let w = word.lowercased().filter(\.isLetter)
        guard syllables(w) >= 2, let e = w.lastIndex(of: "e"), w.distance(from: e, to: w.endIndex) <= 2, e > w.startIndex,
              ["", "s", "d"].contains(String(w[w.index(after: e)...])) else { return false }
        return !vowels.contains(w[w.index(before: e)])
    }
    private static let small: Set<Character> = Set("ゃゅょぁぃぅぇぉャュョァィゥェォ")
    private static let vowels: Set<Character> = Set("aeiouyæøœıəаеёиоуыэюяіїєαεηιουω")
}

import Foundation
import NaturalLanguage

/// Uploaded lyrics hold more than what is sung: who wrote the song, a translation under every line, word
/// times worked out by a program that lost its place. This takes all that out before the lyrics are used.
public enum LyricTidy {
    /// An upload's lines as sung. `title` and `artist` are the song's, for a first line that only names it.
    public static func clean(_ lines: [LyricLine], title: String = "", artist: String = "") -> [LyricLine] {
        words(sungOnly(credits(lines.filter { !isMarker($0.text) }, title: title, artist: artist)))
    }

    /// "[Chorus]", "【Verse 2】": names a part of the song.
    static func isMarker(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count > 2 && ((t.hasPrefix("[") && t.hasSuffix("]")) || (t.hasPrefix("【") && t.hasSuffix("】")))
    }

    // MARK: Who made it

    private static func pattern(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: .caseInsensitive)
    }
    /// Never sung, wherever they stand: "作词：…", "Lyrics by: …", "작곡: …".
    private static let credit = pattern(
        #"^\s*(((作|填|编|編)?(词|詞|曲)|作[词詞]\s*[/／&、]?\s*作?曲|[词詞]\s*[/／&、]?\s*曲|[编編]曲|(制|製)作人?|(监|監)(制|製)|混音|(录|錄)音|母(带|帶)|和(声|聲)|吉他|(贝|貝)斯|鼓|(键|鍵)(盘|盤)|演唱|原唱|歌手|出品|(发|發)行|作詞|作曲|編曲|歌|작사|작곡|편곡|노래|lyrics|lyricists?|composers?|music|songwriters?|producers?|arrange(r|ment)|vocals?|artist|title|album)(\s*by)?\s*[:：]"#
        + #"|(作[词詞]|作曲|[编編]曲)\s*[/／・]?\s*作?曲?\s+\S)"#)
    /// The same without a colon, believed only before the first sung line and after the last.
    private static let creditAtEdge = pattern(
        #"^\s*((lyrics?|words|music|composed|written|produced|arranged|lrc|subtitles?|synced|transcribed|translated)([\s,&/]+(and\s+)?(lyrics?|words|music|composed|written|produced|arranged))*\s+by\b|by\s*[:：]|.*\b(www\.|https?://|rentanadviser))"#)
    /// "Guitar: a name", beside a line that is certainly a credit.
    private static let labelled = pattern(#"^[^:：]{1,24}[:：]\s*\S"#)
    /// "男：", "Both:": who sings the line.
    private static let singer = pattern(#"^\s*([男女合](声|聲)?|(男女)?合唱|齐|both|all|together|he|she|him|her)\s*[:：]"#)

    private static func has(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// Takes out the lines that say who wrote, played and sang the song, and an opening line that only
    /// gives its name.
    static func credits(_ lines: [LyricLine], title: String, artist: String) -> [LyricLine] {
        var out = lines.map { has(credit, $0.text) }
        guard !lines.isEmpty else { return [] }
        let name = LyricPick.key(FlowerGenome.cleanTitle(title)), who = LyricPick.key(artist)
        /// The title and the artist, and little else. (Not a line that only has the title in it.)
        func heading(_ s: String) -> Bool {
            guard !name.isEmpty, !who.isEmpty, name != who else { return false }
            var rest = " \(LyricPick.key(s)) "
            for part in name.count > who.count ? [name, who] : [who, name] {
                guard let r = rest.range(of: " \(part) ") else { return false }
                rest.replaceSubrange(r, with: " ")
            }
            return rest.filter { $0 != " " }.count <= 12
        }
        // A name before several lines is a singer's, not a player's.
        func label(_ s: String) -> String { LyricPick.key(String(s.prefix { $0 != ":" && $0 != "：" })) }
        var labels: [String: Int] = [:]
        for l in lines where has(labelled, l.text) { labels[label(l.text), default: 0] += 1 }
        func player(_ s: String) -> Bool { has(labelled, s) && !has(singer, s) && labels[label(s)] == 1 }
        func edge(_ i: Int) -> Bool { out[i] || has(creditAtEdge, lines[i].text) || !Interlude.sung(lines[i]) }
        let named = Set(lines.indices.prefix(3).filter { heading(lines[$0].text) })
        for i in named { out[i] = true }
        // From each end inwards, as long as the lines are credits (or have no words).
        for (order, start) in [(Array(lines.indices), true), (lines.indices.reversed(), false)] {
            var seen = false                                  // a sure credit: at the start, plain labels after it are more
            for i in order {
                if edge(i) {
                    let sung = Interlude.sung(lines[i])
                    seen = seen || (sung && !named.contains(i)); out[i] = out[i] || sung
                } else if seen, start, player(lines[i].text) { out[i] = true }
                else { break }
            }
        }
        let kept = zip(lines, out).filter { !$1 }.map(\.0)
        return kept.contains(where: Interlude.sung) ? kept : lines
    }

    // MARK: A translation under every line

    /// Some uploads give each line two or three times over at one moment: as sung, then how it sounds in
    /// Latin letters, or what it means. Only what is sung is kept (it comes first). Two voices singing at
    /// once now and then are left alone.
    static func sungOnly(_ lines: [LyricLine]) -> [LyricLine] {
        var groups: [[LyricLine]] = []
        for l in lines where Interlude.sung(l) {
            if let t = groups.last?.first?.time, abs(l.time - t) < 0.02 { groups[groups.count - 1].append(l) }
            else { groups.append([l]) }
        }
        let doubled = groups.filter { $0.count > 1 }
        guard groups.count >= 4, doubled.count >= 4 else { return lines }
        let share = Double(doubled.count) / Double(groups.count)
        let written = doubled.filter { Writing.script(of: $0[0].text) != Writing.script(of: $0[1].text) }
        let other = Double(written.count) > 0.7 * Double(doubled.count)
        // In brackets, it is more likely a second voice, unless there is one under most lines.
        let plain = written.filter { !"(（".contains($0[1].text.first ?? " ") }.count
        let translated = share > 0.5 ? other || language(doubled.map { $0[0] }) != language(doubled.map { $0[1] })
            : other && Double(plain) > 0.3 * Double(groups.count)
        return translated ? groups.map { $0[0] } : lines
    }

    /// The language lines are in, taken together. (Two sung lines stamped as one are in the same.)
    private static func language(_ l: [LyricLine]) -> NLLanguage? {
        NLLanguageRecognizer.dominantLanguage(for: l.map(\.text).joined(separator: "\n"))
    }

    // MARK: Word times that can't be right

    /// The fastest anyone sings, in syllables a second; quicker, and the timing is wrong. (The fastest
    /// rap verses run at 9 to 12.)
    static let fastest = 14.0
    /// With more than this share of its lines wrong, none of an upload's word times are believed.
    static let believed = 0.2

    /// Word times come from a program that matches the words to the recording. Where it lost its place it
    /// crams a whole line into an instant. Those lines go back to being timed as a whole; and if it
    /// happened often, so do all the rest.
    static func words(_ lines: [LyricLine]) -> [LyricLine] {
        let timed = lines.filter { !$0.words.isEmpty }
        guard !timed.isEmpty else { return lines }
        let bad = timed.filter { !possible($0) }.count
        let none = Double(bad) > believed * Double(timed.count)
        guard none || bad > 0 else { return lines }
        return lines.map { l in
            guard !l.words.isEmpty, none || !possible(l) else { return l }
            var l = l
            l.words = []
            l.end = nil                                   // the program's, too
            return l
        }
    }

    /// Whether a line's words could be sung in the time they are given.
    static func possible(_ l: LyricLine) -> Bool {
        guard let first = l.words.first else { return true }
        // How long the last word is held isn't always known.
        let known = l.words.last?.end == nil ? l.words.dropLast() : l.words[...]
        let n = known.reduce(0) { $0 + Writing.syllables($1.text) - (Writing.silentEnd($1.text) ? 1 : 0) }
        guard n >= 3 else { return true }
        var end = first.time
        for w in l.words {
            if w.time < end - 1.5 { return false }        // jumps back
            end = max(end, w.end ?? w.time)
        }
        return end - first.time >= n / fastest && abs(first.time - l.time) < 3
    }
}

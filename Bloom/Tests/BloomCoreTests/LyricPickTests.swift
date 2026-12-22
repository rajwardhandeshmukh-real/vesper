import Testing
import Foundation
@testable import BloomCore

/// Several people upload timed lyrics for the same song, and some uploads are careless: late, or
/// missing lines. Vesper must show the timing the careful uploads agree on, and the most complete one.
@Suite struct LyricPickTests {
    // The song as sung: an opening call, then four verses, each followed by a chorus line sung three times.
    static let truth: [(Double, String)] = {
        var out: [(Double, String)] = [(40.5, "Look over here, look over here"),
                                       (44.2, "Look over here, look over here"),
                                       (51.2, "Ladies and gentlemen, here we go")]
        var t = 62.0
        for v in 0..<4 {
            for k in 0..<5 { out.append((t, "Verse \(v) line \(k) with a few more words")); t += 3.1 }
            for _ in 0..<3 { out.append((t, "Let us raise a glass for the ones who stayed")); t += 2.4 }
            t += 12
        }
        return out
    }()
    static let length = 240.0

    static func lines(_ l: [(Double, String)]) -> [LyricLine] { l.map { LyricLine(time: $0.0, text: $0.1) } }
    /// A careful upload: off from the singing by a few hundredths of a second here and there.
    static func careful(_ l: [(Double, String)], _ seed: Double) -> [LyricLine] {
        lines(l.enumerated().map { i, x in (x.0 + 0.12 * sin(Double(i) * 1.7 + seed), x.1) })
    }
    /// A careless upload: no opening, and 3 s late at first, catching up by the end.
    static let late: [LyricLine] = lines(truth.dropFirst(3).map { t, s in (t + 3 * (1 - (t - 62) / (201 - 62)), s) })
    static let shorter = careful(Array(truth.dropFirst(3)), 1)       // careful, but without the opening
    static let complete = careful(truth, 2)                          // careful, and has it all

    static func pick(_ c: [[LyricLine]], durations: [Double?]? = nil) -> [LyricLine]? {
        let d = durations ?? c.map { _ in length }
        return LyricPick.best(zip(c, d).map { LyricPick.Candidate(lines: $0, duration: $1) }, duration: length)?.lines
    }

    @Test func theTimingTheCarefulUploadsAgreeOnWins() throws {
        // The careless one is LRCLIB's exact match, so it comes first (as for "Runaway").
        let got = try #require(Self.pick([Self.late, Self.shorter, Self.complete]))
        #expect(got == Self.complete)
        #expect(got.first?.time == Self.complete.first?.time, "the opening is there")
    }

    @Test func copiesOfOneUploadCountOnce() {
        // The same careless upload, uploaded three times, does not outvote two careful ones.
        #expect(Self.pick([Self.late, Self.late, Self.late, Self.shorter, Self.complete]) == Self.complete)
    }

    @Test func whenNoTwoAgreeTheMoreCompleteWins() {
        #expect(Self.pick([Self.late, Self.complete]) == Self.complete)
        // As complete as each other: keep the exact match.
        #expect(Self.pick([Self.late, Self.shorter]) == Self.late)
    }

    @Test func otherVersionsOfTheSongAreLeftOut() {
        // A radio edit (another length, other timing) is never used for the album version.
        let edit = Self.lines(Self.truth.map { ($0.0 - 20, $0.1) })
        #expect(Self.pick([edit, Self.shorter], durations: [180, Self.length]) == Self.shorter)
        // Nor are lyrics that run on past the end of the song.
        let longer = Self.lines(Self.truth.map { ($0.0 * 1.3, $0.1) })
        #expect(Self.pick([longer, Self.shorter], durations: [nil, nil]) == Self.shorter)
    }

    @Test func realWordTimingWinsWhenItIsAsComplete() {
        var worded = Self.complete
        for i in worded.indices {
            let parts = worded[i].text.split(separator: " ").map(String.init)
            worded[i].words = parts.enumerated().map { k, w in LyricWord(text: w, time: worded[i].time + Double(k) * 0.3) }
        }
        #expect(Self.pick([Self.complete, worded, Self.shorter]) == worded)
        // But never at the cost of the opening.
        var wordedShort = Self.shorter
        wordedShort[0].words = [LyricWord(text: "Verse", time: wordedShort[0].time)]
        #expect(Self.pick([wordedShort, Self.complete]) == Self.complete)
    }

    @Test func aTieGoesToTheMoreCompleteSide() {
        // The careless upload and a near copy of it (one word changed) agree with each other, as do the
        // two careful ones: one each. The careful side has the opening, so it wins.
        var nearCopy = Self.late
        nearCopy[2].text = nearCopy[2].text.replacingOccurrences(of: "few", with: "couple")
        #expect(Self.pick([Self.late, nearCopy, Self.shorter, Self.complete]) == Self.complete)
    }

    @Test func junkTimingIsNeverUsed() {
        // Every line stamped 0:00 (it happens): not a timing at all.
        let junk = Self.lines(Self.truth.map { (0, $0.1) })
        #expect(Self.pick([junk, Self.shorter]) == Self.shorter)
        #expect(Self.pick([junk]) == nil, "so the words alone are shown instead")
        // Nor lines crammed into a few seconds.
        let crammed = Self.lines(Self.truth.enumerated().map { (Double($0.offset) * 0.05, $0.element.1) })
        #expect(Self.pick([crammed]) == nil)
    }

    @Test func instrumentalVersionsAreKnownByTheirTitle() {
        #expect(LyricPick.isInstrumental(title: "Runaway (Instrumental)"))
        #expect(LyricPick.isInstrumental(title: "Runaway - Instrumental"))
        #expect(LyricPick.isInstrumental(title: "Runaway [Karaoke Version]"))
        #expect(!LyricPick.isInstrumental(title: "Runaway (feat. Pusha T)"))
        #expect(!LyricPick.isInstrumental(title: "Instrumental (Intro)"))
    }

    @Test func aLoneUploadIsUsedAndNothingGivesNothing() {
        #expect(Self.pick([Self.late]) == Self.late)
        #expect(Self.pick([]) == nil)
    }

    // MARK: Two camps

    /// A song whose hook comes round every 13.4 s, as sung.
    static let hook: [(Double, String)] = {
        var out: [(Double, String)] = []
        for k in 0..<3 {
            out.append((11.5 + 13.4 * Double(k), "Tell the garden I am coming home"))
            if k < 2 { out.append((19.6 + 13.4 * Double(k), "Coming home")) }
        }
        for k in 0..<8 { out.append((54.3 + 3.4 * Double(k), "Another evening, line number \(k) of the verse")) }
        return out
    }()
    /// The same song timed badly by a program: late, and unevenly so.
    static let uneven: [(Double, String)] = {
        let off = [1.5, 1.2, 0.6, -1.1, 0.8, 1.2, 4.8, 2.3, 0.2, 0.9, 0.1, 1.4, 0.3]
        return zip(hook, off).map { ($0.0 + $1, $0.1) }.sorted { $0.0 < $1.0 }
    }()
    /// The same upload again, every time moved by a few hundredths of a second.
    static func copy(_ l: [(Double, String)], _ seed: Int) -> [LyricLine] {
        lines(l.enumerated().map { i, x in (x.0 + 0.05 * sin(Double(i * 7 + seed * 13)), x.1) })
    }
    /// Lines with a time for every word, as the program gives them.
    static func worded(_ l: [(Double, String)]) -> [LyricLine] {
        lines(l).map { l in
            var l = l
            l.words = l.text.split(separator: " ").enumerated().map { k, w in
                LyricWord(text: String(w), time: l.time + Double(k) * 0.3, end: l.time + Double(k) * 0.3 + 0.28)
            }
            l.end = l.words.last?.end
            return l
        }
    }
    static func best(_ c: [LyricPick.Candidate], title: String = "", artist: String = "") -> [LyricLine]? {
        LyricPick.best(c, duration: length, title: title, artist: artist)?.lines
    }

    @Test func thePersonsLinesWinOverTheProgramsInOneUpload() throws {
        // As happened with a real song: LRCLIB's exact match held good line times, tapped in by a person,
        // and a program's word times that put the first line 1.5 s late. Only the program's were used.
        let one = LyricPick.Candidate.from(synced: Self.lines(Self.hook), file: Self.worded(Self.uneven), duration: Self.length)
        #expect(one.count == 2 && !one[0].byProgram && one[1].byProgram)
        let got = try #require(Self.best(one))
        for (g, h) in zip(got, Self.hook) { #expect(abs(g.time - h.0) <= LyricPick.sameLine, "on time") }
        // A line the two agree on keeps the program's word times; the first, 1.5 s apart, does not.
        #expect(got[0].words.isEmpty)
        #expect(got.contains { !$0.words.isEmpty })
    }

    @Test func theProgramSpeaksWithOneVoiceHoweverOftenItWasUploaded() {
        // Ten uploads of the program's bad timing, each a hair different, against one person and one
        // upload where the program got it right.
        let person = LyricPick.Candidate(lines: Self.lines(Self.hook), duration: Self.length)
        let right = LyricPick.Candidate(lines: Self.worded(Self.hook.map { ($0.0 + 0.07, $0.1) }), duration: Self.length, byProgram: true)
        let wrong = (0..<10).map { k in
            LyricPick.Candidate(lines: Self.worded(Self.uneven.map { ($0.0 + 0.2 * Double(k % 3), $0.1) }), duration: Self.length, byProgram: true)
        }
        for order in [wrong + [person, right], [person] + wrong + [right]] {
            #expect(abs((Self.best(order)?.first?.time ?? 0) - 11.5) < 0.1)
        }
    }

    @Test func alteredCopiesOfABadUploadDoNotOutvoteTwoGoodOnes() {
        let good = [Self.careful(Self.hook, 0), Self.careful(Self.hook, 2)]
        let bad = (0..<6).map { Self.copy(Self.uneven, $0) }
        #expect(good.contains(Self.pick(bad + good) ?? []))
        #expect(good.contains(Self.pick(good + bad) ?? []))
    }

    @Test func aSongWhoseRepeatsComeRoundEvenlyIsTimedToTheMusic() {
        // One upload each: the verse comes again 60 s later. In one, every line comes 60 s later; in the
        // other they are up to 1.4 s out.
        let verse = (0..<6).map { (10 + 4 * Double($0), "Verse line \($0) with a few words") }
        let even = Self.lines(verse + verse.map { ($0.0 + 60, $0.1) })
        let off = [0.4, -0.9, 1.4, 0.1, -0.6, 1.1]
        let rough = Self.lines(verse.map { ($0.0 + 0.8, $0.1) } + zip(verse, off).map { ($0.0 + 60.8 + $1, $0.1) })
        #expect(Self.pick([rough, even]) == even)
        #expect(Self.pick([even, rough]) == even)
    }

    @Test func threeVoicesPutASingleLineRight() throws {
        // The most complete upload has one line 2 s late; the two others agree on it.
        var out = Self.careful(Self.truth, 0)
        out[10].time += 2
        let got = try #require(Self.pick([out, Self.shorter, Self.careful(Array(Self.truth.dropFirst(3)), 3)]))
        #expect(got.count == out.count)
        #expect(abs(got[10].time - Self.truth[10].0) < 0.2)
        #expect(got[5].time == out[5].time, "the others stay as they were")
    }

    @Test func anOpeningMostUploadsHaveIsPutBack() throws {
        // One word sung long before the first verse: too little for "as complete" to notice it is missing.
        let song = [(13.4, "Yeah")] + Self.truth.dropFirst(3)
        let without = Self.careful(Array(song.dropFirst()), 0)
        let one = Self.careful(song, 1), two = Self.careful(song, 3)
        let got = try #require(Self.pick([without, one, two]))
        #expect(got.count == song.count && got[0].text == "Yeah" && abs(got[0].time - 13.4) < 0.2)
        // A first line the others have a little earlier is not sung twice.
        var early = one, late = without
        early[0] = LyricLine(time: 60.4, text: "Verse 0")
        var early2 = two; early2[0] = LyricLine(time: 60.3, text: "Verse 0")
        late[0].time = 62
        #expect(LyricPick.opened(late, [late, early, early2].map { LyricPick.Info(.init(lines: $0, duration: nil)) },
                                 [(0, 0), (1, 1), (2, 2)]) == late)
    }

    @Test func aVersionOfAnotherLengthIsNotMixedIn() {
        // The app plays a version nobody timed: the uploads closest to its length are used, not a mix.
        let near = Self.lines(Self.truth), far = Self.lines(Self.truth.map { ($0.0 + 30, $0.1) })
        #expect(Self.pick([far, far, near], durations: [300, 300, 250]) == near)
    }

    @Test func aSongIsShownInOneWayOfWriting() {
        let hindi = Self.lines((0..<8).map { (10 + 4 * Double($0), "रात का फूल नंबर \($0) खिलता है") })
        let spelt = Self.lines((0..<8).map { (10.1 + 4 * Double($0), "raat ka phool number \($0) khilta hai") })
        func c(_ l: [LyricLine]) -> LyricPick.Candidate { .init(lines: l, duration: Self.length) }
        #expect(Self.best([c(spelt), c(hindi)], title: "Raat Ka Phool") == hindi, "level: as it is written")
        #expect(Self.best([c(spelt), c(spelt), c(hindi)], title: "Raat Ka Phool") == spelt, "as most people have it")
        #expect(Self.best([c(spelt), c(spelt), c(hindi)], title: "रात का फूल") == hindi, "as its title is written")
        // A Japanese song whose title is all Chinese characters, and one Chinese translation.
        let kana = Self.lines((0..<8).map { (10 + 4 * Double($0), "夜の庭で花が\($0)回ひらく") })
        let chinese = Self.lines((0..<8).map { (10 + 4 * Double($0), "夜里花园的花开了\($0)次") })
        #expect(Self.best([c(chinese), c(kana), c(kana)], title: "夜庭") == kana)
    }

    @Test func traditionalAndSimplifiedChineseAreTheSameWords() {
        #expect(LyricPick.key("夜裡的花園") == LyricPick.key("夜里的花园"))
    }

    @Test func aSongFoundByTitleAloneMustBeTheSameSong() {
        func same(_ t: String, _ a: String, _ d: Double?) -> Bool {
            LyricPick.isSong(title: "밤의 꽃", artist: "비비", duration: 146, found: (t, a, d))
        }
        #expect(same("Night Flower (밤의 꽃)", "BIBI", 147))
        #expect(same("밤의 꽃", "비비", 146))
        #expect(!same("밤의 꽃", "이승환", 146), "someone else's song of that name")
        #expect(!same("밤의 꽃", "BIBI", 130), "another length")
        #expect(!same("Night Flower", "BIBI", 146))
        #expect(!same("밤의 꽃", "BIBI", nil))
    }
}

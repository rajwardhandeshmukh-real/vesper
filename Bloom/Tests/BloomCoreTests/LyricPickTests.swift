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
}

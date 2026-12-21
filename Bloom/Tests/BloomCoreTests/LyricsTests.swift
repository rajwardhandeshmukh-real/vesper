import Testing
@testable import BloomCore

@Suite struct LyricsTests {
    let sample = """
    [ar:Someone]
    [ti:Something]
    [00:12.00]First line
    [00:15.50][01:02.50]Chorus line
    [00:20.25]
    [00:21.10]Third line
    """

    @Test func parsesTimesAndSorts() {
        let lines = LRC.parse(sample)
        #expect(lines.map(\.time) == [12, 15.5, 20.25, 21.1, 62.5])
        #expect(lines[0].text == "First line")
        #expect(lines[4].text == "Chorus line")
        #expect(lines[2].text == "")                 // instrumental gap stays as a blank line
    }

    @Test func indexFollowsPositionIncludingSeekBack() {
        let lines = LRC.parse(sample)
        #expect(LRC.index(at: 5, in: lines) == nil)
        #expect(LRC.index(at: 12, in: lines) == 0)
        #expect(LRC.index(at: 16, in: lines) == 1)
        #expect(LRC.index(at: 70, in: lines) == 4)
        #expect(LRC.index(at: 13, in: lines) == 0)   // seek back
    }

    @Test func plainLyricsAreSpreadOverTheSong() {
        let lines = LRC.plain("a\nb\n\nc", duration: 100)
        #expect(lines.map(\.text) == ["a", "b", "c"])
        #expect(lines.first!.time > 0 && lines.last!.time < 100)
        #expect(LRC.plain("", duration: 100).isEmpty)
    }

    @Test func unsyncedLyricsSpreadEvenWithoutALength() {
        let lines = LRC.plain("a\nb\nc", duration: 0)
        #expect(lines.count == 3)
        #expect(zip(lines, lines.dropFirst()).allSatisfy { $1.time > $0.time + 1 })
    }

    @Test func aTempoFromWordsNeverCrashesOnJunkTimes() {
        #expect(Rhythm.tempoFromOnsets(Array(repeating: 0.1, count: 40)) == nil)
        #expect(Rhythm.tempoFromOnsets((0..<40).map { Double($0) * 0.01 }) == nil)
    }
}

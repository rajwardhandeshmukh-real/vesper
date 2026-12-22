import Testing
import Foundation
@testable import BloomCore

/// A second voice (written in brackets) sings under the line; louder words come out bigger.
/// All lines here are made up.
@Suite struct VoicesTests {
    func timed(_ lrc: String) -> [LyricLine] { LRC.timed(LRC.parse(lrc)) }
    func texts(_ w: [LyricWord]) -> [String] { w.map(\.text) }

    // MARK: Second voice

    @Test func trailingEchoGoesUnder() {
        let raw = timed("[00:10.00]Hold on to me (hold on)")
        let out = Voices.split(raw)
        #expect(out.count == 1)
        #expect(texts(out[0].words) == ["Hold", "on", "to", "me"])
        #expect(texts(out[0].backing) == ["hold", "on"])
        #expect(out[0].text == "Hold on to me")
        #expect(out[0].backing.map(\.time) == raw[0].words.suffix(2).map(\.time))
        #expect(out[0].backing.map(\.end) == raw[0].words.suffix(2).map(\.end))
    }

    @Test func leadingAndMiddleBrackets() {
        let a = Voices.split(timed("[00:10.00](Oh) here we go"))
        #expect(texts(a[0].backing) == ["Oh"])
        #expect(texts(a[0].words) == ["here", "we", "go"])
        let b = Voices.split(timed("[00:10.00]Run (run) away"))
        #expect(texts(b[0].words) == ["Run", "away"])
        #expect(texts(b[0].backing) == ["run"])
    }

    @Test func aWordWithItsEchoInsideIsSplit() throws {
        let raw = timed("[00:10.00]Oh baby(yeah) come")
        let out = Voices.split(raw)
        #expect(texts(out[0].words) == ["Oh", "baby", "come"])
        #expect(texts(out[0].backing) == ["yeah"])
        let whole = raw[0].words[1]
        let main = out[0].words[1], echo = out[0].backing[0]
        #expect(main.time == whole.time)
        #expect(echo.time > main.time)
        let mainEnd = try #require(main.end), echoEnd = try #require(echo.end), wholeEnd = try #require(whole.end)
        #expect(mainEnd <= echo.time + 1e-9)
        #expect(echoEnd <= wholeEnd + 1e-9)
    }

    @Test func punctuationStaysWithItsWord() {
        let out = Voices.split(timed("[00:10.00]Come back (come back), please"))
        #expect(texts(out[0].words) == ["Come", "back", "please"])
        #expect(texts(out[0].backing) == ["come", "back,"])
        #expect(!out[0].words.contains { $0.text.allSatisfy { !$0.isLetter } })
    }

    @Test func aBracketLineAnswersTheLineBefore() {
        let out = Voices.split(timed("""
        [00:10.00]Light me up
        [00:12.00](light me up)
        [00:20.00]Turn me slowly round
        [00:31.00](far away now)
        """))
        #expect(out.count == 3)
        #expect(out[0].text == "Light me up")
        #expect(texts(out[0].backing) == ["light", "me", "up"])
        #expect(out[0].backing[0].time >= 12)
        #expect(out[1].backing.isEmpty)
        // Nine seconds after the line before: it stands alone, at the second voice's size.
        #expect(out[2].words.isEmpty)
        #expect(texts(out[2].backing) == ["far", "away", "now"])
        #expect(out[2].text == "far away now")
        #expect(Interlude.sung(out[2]))
    }

    @Test func aBracketLineFirstStandsAlone() {
        let out = Voices.split(timed("""
        [00:05.00](ooh la la)
        [00:09.00]Here we go
        """))
        #expect(out.count == 2)
        #expect(out[0].words.isEmpty)
        #expect(texts(out[0].backing) == ["ooh", "la", "la"])
        #expect(texts(out[1].words) == ["Here", "we", "go"])
    }

    @Test func linesSungTogetherOverlap() {
        let raw = timed("""
        [00:10.00]We were young and wild
        [00:10.10]Never again
        [00:16.00]Next line
        """)
        // Sung at the same time: the first line still gets a natural pace, not 0.1 s.
        #expect(raw[0].words.last!.time > 11)
        let out = Voices.split(raw)
        #expect(out.count == 2)
        #expect(texts(out[0].words) == ["We", "were", "young", "and", "wild"])
        #expect(texts(out[0].backing) == ["Never", "again"])
        #expect(texts(out[1].words) == ["Next", "line"])
    }

    @Test func bracketsLeftOpenCloseOnTheNextLine() {
        let out = Voices.split(timed("""
        [00:10.00](ooh I
        [00:12.00]want you)
        [00:16.00]Then the words
        """))
        let all = out.flatMap { $0.words + $0.backing }
        #expect(texts(all) == ["ooh", "I", "want", "you", "Then", "the", "words"])
        #expect(!all.contains { $0.text.contains("(") || $0.text.contains(")") })
        #expect(!out.contains { $0.text.contains("(") || $0.text.contains(")") })
        #expect(out.filter { !$0.words.isEmpty }.map(\.text) == ["Then the words"])
    }

    @Test func linesWithoutBracketsAreLeftAlone() {
        let raw = timed("[00:10.00]Plain words, nothing else\n[00:14.00]Another one")
        let out = Voices.split(raw)
        #expect(out.map(\.text) == raw.map(\.text))
        #expect(out.map(\.words) == raw.map(\.words))
        #expect(out.allSatisfy { $0.backing.isEmpty })
    }

    @Test func preparingTwiceChangesNothing() {
        let raw = timed("""
        [00:05.00](ooh la la)
        [00:09.00]Hold on to me (hold on)
        [00:11.50](hold on)
        [00:14.00]Oh baby(yeah) come
        [00:20.00]We were young
        [00:20.10]Never again
        [00:26.00](ooh I
        [00:28.00]want you)
        [00:40.00]I said NO, stop!
        [00:44.00]Hold on to me (hold on)
        """)
        let once = Voices.prepare(raw)
        #expect(Voices.prepare(once) == once)
    }

    @Test func theSecondVoiceCountsInWhenALineIsSaid() {
        let out = Voices.split(timed("[00:10.00]Light me up\n[00:12.00](light me up)\n[00:30.00]Later"))
        #expect(LyricStage.saidEnd(out[0]) == out[0].backing.last!.end)
        #expect(LyricStage.saidEnd(out[0]) > 12)
    }

    @Test func oldSavedLinesStillDecode() throws {
        let old = #"[{"time":1,"text":"a b","end":2,"words":[{"text":"a","time":1},{"text":"b","time":1.5,"end":2}]}]"#
        let lines = try JSONDecoder().decode([LyricLine].self, from: Data(old.utf8))
        #expect(lines[0].backing.isEmpty)
        #expect(lines[0].words[0].loud == nil)
        var l = lines[0]
        l.backing = [LyricWord(text: "echo", time: 1.8, end: 2.2, loud: 1.1)]
        l.words[1].loud = 1.2
        let back = try JSONDecoder().decode(LyricLine.self, from: JSONEncoder().encode(l))
        #expect(back == l)
    }
}

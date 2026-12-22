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

    @Test func aBracketLineStampedWithTheNextGoesUnderTheNext() {
        // Written first but sung with the line after it, not as an answer to the line before.
        let out = Voices.split(timed("""
        [00:10.00]walk along the shore
        [00:12.00](oh oh)
        [00:12.10]talk about the night
        [00:30.00]Later
        """))
        #expect(out.count == 3)
        #expect(texts(out[0].words) == ["walk", "along", "the", "shore"])
        #expect(out[0].backing.isEmpty)
        #expect(texts(out[1].words) == ["talk", "about", "the", "night"])
        #expect(texts(out[1].backing) == ["oh", "oh"])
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

    // MARK: Louder means bigger

    /// Every word of `lines` with how big it is drawn.
    func sizes(_ lines: [LyricLine]) -> [String: Double] {
        var out: [String: Double] = [:]
        for l in lines { for w in l.words + l.backing { out[w.text] = max(out[w.text] ?? 0, w.size) } }
        return out
    }

    @Test func theChorusIsLouder() {
        let out = Voices.prepare(timed("""
        [00:10.00]I keep on running back to you
        [00:20.00]Light me up again tonight
        [00:40.00]Light me up again tonight
        [01:00.00]Light me up again tonight
        """))
        #expect(out[0].words.allSatisfy { $0.size == 1 })
        for l in out.dropFirst() { #expect(l.words.allSatisfy { $0.size >= 1.12 }) }
    }

    @Test func shoutedWordsAreBigger() {
        let s = sizes(Voices.prepare(timed("""
        [00:02.00]walking slowly down the road at night
        [00:06.00]thinking about the things you told me
        [00:10.00]I said NO
        [00:14.00]then stop!
        [00:18.00]we drove to NYC and the D.J. played
        """)))
        #expect(s["NO"]! >= 1.18)
        #expect(s["I"] == 1)
        #expect(s["said"] == 1)
        #expect(s["stop!"]! >= 1.12)
        #expect(s["then"]! < s["stop!"]!)
        // Letters standing for a name are not shouting.
        #expect(s["NYC"] == 1)
        #expect(s["D.J."] == 1)
    }

    @Test func allCapitalsIsNotShouting() {
        let out = Voices.prepare(timed("""
        [00:02.00]WALKING SLOWLY DOWN THE ROAD
        [00:06.00]THINKING ABOUT THE THINGS YOU SAID
        [00:10.00]I CAN NOT LET YOU GO
        """))
        #expect(out.allSatisfy { $0.words.allSatisfy { $0.size < 1.1 } })
    }

    @Test func heldAndStretchedWordsSwell() {
        let held = LyricLine(time: 10, text: "Stay with me", end: 12.6, words: [
            LyricWord(text: "Stay", time: 10, end: 10.2),
            LyricWord(text: "with", time: 10.2, end: 10.4),
            LyricWord(text: "me", time: 10.4, end: 12.6),
        ])
        let out = Voices.prepare([held] + timed("[00:20.00]oh baby sooo good"))
        let me = out[0].words[2], stay = out[0].words[0]
        #expect(me.size >= 1.18)
        #expect(me.held == 1)
        #expect(stay.held == 0)
        #expect(stay.size == 1)
        let sooo = out[1].words.first { $0.text == "sooo" }!
        #expect(sooo.size >= 1.15)
        #expect(sooo.held == 1)
        #expect(out[1].words.first { $0.text == "good" }!.size == 1)
    }

    @Test func loudnessStaysInRange() {
        let shout = LyricLine(time: 10, text: "Hey NOOOO!", end: 14, words: [
            LyricWord(text: "Hey", time: 10, end: 10.3),
            LyricWord(text: "NOOOO!", time: 10.3, end: 13.8),
        ])
        var again = shout; again.time = 30; again.words = shout.words.map { var w = $0; w.time += 20; w.end! += 20; return w }
        let out = Voices.prepare([shout] + timed("[00:20.00]quiet words in between here") + [again])
        for l in out { for w in l.words + l.backing { #expect((1...1.32).contains(w.size)) } }
        #expect(out[0].words[1].size == 1.32)
    }

    @Test func theSecondVoiceIsLoudToo() {
        let out = Voices.prepare(timed("[00:10.00]we walk along the shore (HEY)\n[00:14.00]and talk about the night"))
        #expect(out[0].backing[0].size >= 1.18)
    }

    // MARK: When a line leaves

    @Test func aLineStaysUpForItsSecondVoice() {
        let lines = Voices.prepare(timed("[00:10.00]Light me up\n[00:12.00](light me up)\n[00:30.00]Later on"))
        let said = LyricStage.saidEnd(lines[0])
        #expect(said > 12)
        #expect(LyricStage.stages(at: said + 0.5, in: lines).contains { $0.index == 0 })
        let gone = LyricStage.exitAt(lines, 0) + LyricStage.leaveSpread(lines[0]) + LyricStage.leave
        #expect(LyricStage.stages(at: gone - 0.05, in: lines).contains { $0.index == 0 })
        #expect(!LyricStage.stages(at: gone + 0.05, in: lines).contains { $0.index == 0 })
        #expect(gone < said + 2.5)
    }

    @Test func aLineFallingAwayIsKeptWhileTwoMoreComeIn() {
        // Quick lines under a second apart: the first is still falling as the third rises in.
        let lines = Voices.prepare(timed("[00:10.00]one two three four\n[00:10.80]five six\n[00:11.60]seven eight"))
        let gone = LyricStage.exitAt(lines, 0) + LyricStage.leaveSpread(lines[0]) + LyricStage.leave
        #expect(gone > lines[2].time - LyricStage.lead)
        #expect(LyricStage.stages(at: gone - 0.02, in: lines).contains { $0.index == 0 })
    }

    @Test func aFallingLineIsKeptOnVeryQuickLines() {
        // Lines under half a second apart: a line can still be falling when three more are up.
        let lines = Voices.prepare(timed("[00:10.00]one two\n[00:10.50]three four\n[00:10.90]five six\n[00:11.30]seven eight\n[00:20.00]Later"))
        for j in 0..<4 {
            let gone = LyricStage.gone(lines, j)
            for t in stride(from: lines[j].time, to: gone - 0.01, by: 0.02) {
                #expect(LyricStage.stages(at: t, in: lines).contains { $0.index == j }, "line \(j) missing at \(t)")
            }
        }
    }

    @Test func dotsWaitForTheLettersToFall() throws {
        let lines = Voices.prepare(timed("[00:10.00]Light me up\n[00:12.00](light me up)\n[00:30.00]Later on"))
        let g = try #require(Interlude.gaps(in: lines, duration: 60).first { $0.end == 30 })
        #expect(g.start >= LyricStage.exitAt(lines, 0) + LyricStage.leaveSpread(lines[0]) + LyricStage.leave - 1e-9)
    }

    @MainActor @Test func theModelShowsThePreparedLines() {
        let m = NowPlayingModel()
        let raw = LRC.parse("[00:10.00]Hold on to me (hold on)\n[00:14.00]Next line")
        m.setLyrics(raw, synced: true)
        #expect(m.lyrics == LRC.timed(raw))                 // as fetched: what is saved
        #expect(m.shownLyrics == Voices.prepare(m.lyrics))
        #expect(m.shownLyrics[0].backing.map(\.text) == ["hold", "on"])
    }
}

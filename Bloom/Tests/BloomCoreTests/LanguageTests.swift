import Testing
import Foundation
@testable import BloomCore

/// Songs in every language: words found where there are no spaces, joined letters kept whole, lines read
/// from the right, and what is not sung taken out. All the lines are made up.
@Suite struct LanguageTests {
    static func timed(_ text: String, for d: Double = 6) -> LyricLine {
        LRC.timed([LyricLine(time: 10, text: text), LyricLine(time: 10 + d, text: "la")])[0]
    }

    // MARK: Words

    @Test(arguments: ["夜の庭で花がゆっくり目を覚ます", "夜里的花园慢慢开出一朵花", "ดอกไม้ค่อยๆบานในคืนที่เงียบสงบ"])
    func aLineWithoutSpacesIsLitWordByWord(_ text: String) {
        let l = Self.timed(text)
        #expect(l.words.count >= 4, "not all at once")
        #expect(LyricWord.text(l.words) == text, "nothing lost, no spaces put in")
        #expect(LyricLook.letters(for: l).main.allSatisfy { $0.time != nil }, "none drawn either")
        for (a, b) in zip(l.words, l.words.dropFirst()) { #expect(b.time > a.time) }
    }

    @Test func spacesStayWhereTheyAreWritten() {
        let l = Self.timed("君と walk in the 庭 今夜")
        #expect(LyricWord.text(l.words) == "君と walk in the 庭 今夜")
        #expect(Self.timed("At night the flower opens").words.map(\.text) == ["At", "night", "the", "flower", "opens"])
        #expect(Self.timed("At night").words.allSatisfy { $0.glued == nil })
    }

    @Test func marksStayWithTheirWord() {
        let words = Self.timed("「夜の花」が咲く。").words.map(\.text)
        #expect(words.first?.hasPrefix("「") == true)
        #expect(words.last?.hasSuffix("。") == true)
        #expect(!words.contains { $0 == "「" || $0 == "」" || $0 == "。" })
    }

    @Test func theProgramsPiecesAreFittedToTheLine() {
        func fit(_ p: [String], _ line: String) -> [LyricWord] {
            LyricsFile.fitted(p.enumerated().map { LyricWord(text: $0.element, time: Double($0.offset), end: Double($0.offset) + 1) }, to: line)
        }
        // One character each, in a language without spaces: no spaces drawn between them.
        let ja = fit(["夜", "の", "花"], "夜の花")
        #expect(ja.map(\.glued) == [true, true, nil] && LyricWord.text(ja) == "夜の花")
        // Pieces of one written word are joined.
        let en = fit(["flow", "er", "opens"], "flower opens")
        #expect(en.map(\.text) == ["flower", "opens"] && en[0].end == 2)
        // Words that don't match the line are left alone.
        #expect(fit(["some", "thing"], "other words").map(\.text) == ["some", "thing"])
    }

    @Test func fastSongsAreTimedFast() {
        // Eight syllables every 1.4 s: the words must fit in the time there is, not run into the next line.
        let quick = LRC.timed((0..<10).map { LyricLine(time: 10 + 1.4 * Double($0), text: "Running through the garden at night") })
        for l in quick.dropLast() { #expect(l.words.last!.time < l.time + 1.2) }
        // A slow song's words are spread out more.
        let slow = LRC.timed((0..<10).map { LyricLine(time: 10 + 6 * Double($0), text: "Running through the garden at night") })
        #expect(slow[0].words.last!.time - slow[0].time > 1.5 * (quick[0].words.last!.time - quick[0].time))
    }

    // MARK: How it is written

    @Test func rightToLeft() {
        #expect(Writing.rightToLeft("في الليل") && Writing.rightToLeft("(בלילה") && Writing.rightToLeft("رات کو"))
        #expect(!Writing.rightToLeft("Night الليل") && !Writing.rightToLeft("12 夜") && !Writing.rightToLeft("..."))
    }

    @Test(arguments: ["في الليل تتفتح", "रात में फूल", "ਰਾਤ ਨੂੰ ਫੁੱਲ", "রাতে ফুল"])
    func joinedLettersAreDrawnAsOneWord(_ text: String) {
        let l = Self.timed(text)
        let pieces = LyricLook.letters(for: l).main.filter { $0.time != nil }
        #expect(pieces.map(\.text) == text.split(separator: " ").map(String.init))
        // The light crosses the word over the time its letters would have taken.
        #expect(pieces.allSatisfy { $0.time!.count == 1 && $0.time!.span > 0 })
        #expect(pieces.allSatisfy { $0.time!.rightToLeft == Writing.rightToLeft(text) })
    }

    @Test func theRingSetsALineFromTheRight() {
        func order(_ text: String) -> String {
            let l = LyricLook.letters(for: Self.timed(text)).main
            return LyricRing.leftToRight(l, 0..<l.count).map { l[$0].text }.joined()
        }
        #expect(order("At night") == "At night")
        #expect(order("בלילה לאט") == String("בלילה לאט".reversed()))
        #expect(order("في الليل") == "الليل في", "joined words keep their own letters in order")
        #expect(order("في my love الليل") == "الليل my love في", "words from the left keep theirs")
    }

    @Test func wideCharactersCountTwice() {
        #expect(Writing.width("夜の花") == 6 && Writing.width("night") == 5)
    }

    @Test func aRepeatedSyllableIsNotAHeldNote() {
        #expect(!Voices.stretched("ラララ") && !Voices.stretched("하하하") && Voices.stretched("sooo"))
    }

    @Test func aChorusWithoutSpacesIsAChorus() {
        #expect(Rhythm.isPhrase(Rhythm.key("夜の花が咲く")) && !Rhythm.isPhrase(Rhythm.key("ああ")))
        #expect(Rhythm.isPhrase(Rhythm.key("Here comes the night")) && !Rhythm.isPhrase(Rhythm.key("yeahyeahyeah")))
    }

    @Test func wideBracketsAreASecondVoice() {
        let l = Voices.splitLine(Self.timed("夜の花が咲く（花が咲く）"))
        #expect(LyricWord.text(l.words) == "夜の花が咲く" && l.text == "夜の花が咲く")
        #expect(LyricWord.text(l.backing) == "花が咲く")
    }

    @Test func titlesLoseWideBracketsToo() {
        #expect(FlowerGenome.cleanTitle("夜の花（Live）") == "夜の花")
        #expect(FlowerGenome.cleanTitle("夜の花【Remix】") == "夜の花")
    }

    // MARK: LRC and the word file

    @Test func anOffsetMovesEveryLine() {
        #expect(LRC.parse("[offset:-500]\n[00:10.00]Night").map(\.time) == [10.5])
        #expect(LRC.parse("[offset:+2000]\n[00:10.00]Night\n[00:01.00]Day").map(\.time) == [0, 8])
        #expect(LRC.parse("[offset:0]\n[00:10.00]Night").map(\.time) == [10])
    }

    @Test func timesInsideALineAreItsWords() {
        let l = LRC.parse("[00:10.00]<00:10.00>Night <00:10.50>flow<00:10.80>er <00:11.40>")[0]
        #expect(l.text == "Night flower")
        #expect(l.words.map(\.text) == ["Night", "flower"])
        #expect(l.words.map(\.time) == [10, 10.5] && l.words[1].end == 11.4)
    }

    @Test func charactersWrittenAsNumbersAreRead() {
        #expect(LyricsFile.scalar(#""caf\xE9 \u591C \U0001F338 \"x\" a\\b""#) == "café 夜 🌸 \"x\" a\\b")
        #expect(LyricsFile.scalar(#""e\u0301""#) == "é")
    }

    // MARK: What is not sung

    static func lrc(_ l: [String]) -> [LyricLine] { l.enumerated().map { LyricLine(time: Double($0.offset) * 4, text: $0.element) } }
    static func clean(_ l: [String], title: String = "", artist: String = "") -> [String] {
        LyricTidy.clean(lrc(l), title: title, artist: artist).map(\.text)
    }

    @Test func creditsAreTakenOut() {
        let sung = ["夜里花园的门开了", "风说：你好吗", "一朵花慢慢开"]
        #expect(Self.clean(["夜花 - 张三", "作词 : 李四", "作曲：王五", "Guitar: 赵六"] + sung, title: "夜花", artist: "张三") == sung)
        #expect(Self.clean(["作詞 李四", "編曲 王五"] + sung) == sung)
        #expect(Self.clean(["Lyrics by: A. Person", "Produced by B. Person"] + sung + ["LRC by someone"]) == sung)
    }

    @Test func singingIsNeverTakenForACredit() {
        let sung = ["Written by the moonlight on the wall", "Music in the garden", "She said: come home", "Lyrics on my mind", "Hear the music by the river"]
        #expect(Self.clean(["First we dance"] + sung + ["Then we go"]) == ["First we dance"] + sung + ["Then we go"])
        // Nothing but credits: better those than nothing.
        #expect(Self.clean(["作词：李四"]) == ["作词：李四"])
    }

    @Test func partNamesAreTakenOut() {
        #expect(Self.clean(["[Chorus]", "Night after night", "【間奏】", "[oh] come back"]) == ["Night after night", "[oh] come back"])
    }

    @Test func aTranslationUnderEveryLineIsTakenOut() {
        let pairs = (0..<6).flatMap { k in
            [LyricLine(time: 4 * Double(k), text: "夜の花が\(k)回ひらく"), LyricLine(time: 4 * Double(k), text: "The night flower opens \(k) times")]
        }
        #expect(LyricTidy.sungOnly(pairs).map(\.text) == (0..<6).map { "夜の花が\($0)回ひらく" })
        // Two voices at once now and then are both sung.
        var duet = (0..<10).map { LyricLine(time: 4 * Double($0), text: "Line \($0) of the song") }
        duet.insert(LyricLine(time: 8, text: "Oh I hear you"), at: 3)
        duet.insert(LyricLine(time: 16, text: "Come back"), at: 6)
        #expect(LyricTidy.sungOnly(duet) == duet)
    }

    @Test func wordTimesThatCannotBeRightAreDropped() {
        func line(_ t: Double, over d: Double) -> LyricLine {
            let w = ["Running", "through", "the", "garden", "at", "night"]
            return LyricLine(time: t, text: w.joined(separator: " "), end: t + d, words: w.enumerated().map { k, x in
                LyricWord(text: x, time: t + d * Double(k) / 6, end: t + d * Double(k + 1) / 6)
            })
        }
        // One line crammed into a fifth of a second: only that one is timed afresh.
        var l = (0..<10).map { line(10 + 4 * Double($0), over: 2.4) }
        l[3] = line(22, over: 0.2)
        var got = LyricTidy.words(l)
        #expect(got[3].words.isEmpty && got[3].end == nil && got.filter { $0.words.isEmpty }.count == 1)
        // Many of them: none are believed.
        for k in [1, 5, 8] { l[k] = line(l[k].time, over: 0.2) }
        got = LyricTidy.words(l)
        #expect(got.allSatisfy { $0.words.isEmpty })
        // A fast rap verse is possible.
        let rap = (0..<10).map { line(10 + 1.0 * Double($0), over: 0.8) }
        #expect(LyricTidy.words(rap) == rap)
    }
}

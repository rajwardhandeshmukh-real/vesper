import Testing
import Foundation
@testable import BloomCore

/// Ways lyrics went wrong that a reading of the code turned up before anyone met them. All made up.
@Suite struct LyricTrapTests {
    typealias P = LyricPickTests
    static func info(_ l: [(Double, String)]) -> LyricPick.Info { .init(.init(lines: P.lines(l), duration: P.length)) }
    static let verse = (0..<14).map { (30 + 4 * Double($0), "Verse line \($0) with a few words") }

    // MARK: Which timing

    @Test func aRepeatedLineIsMatchedToTheSameMoment() {
        // The chosen upload has the call at 10, 14 and 18 s; the two others only at 14 and 18.
        let call = [(10.0, "Come home"), (14.0, "Come home"), (18.0, "Come home")]
        let own = call + Self.verse, less = Array(call.dropFirst()) + Self.verse
        let u = [Self.info(own), Self.info(less), Self.info(less.map { ($0.0 + 0.05, $0.1) })]
        #expect(LyricPick.settled(u, 0, [(0, 0), (1, 1), (2, 2)]).prefix(3).map(\.time) == [10, 14, 18])
        // And the other way round: the one it lacks is not filled in by moving the rest.
        let v = [Self.info(less), Self.info(own), Self.info(own.map { ($0.0 + 0.05, $0.1) })]
        #expect(LyricPick.settled(v, 0, [(0, 0), (1, 1), (2, 2)]).prefix(2).map(\.time) == [14, 18])
    }

    @Test func halfASongIsNotTakenForItsEvenRepeats() {
        // Every verse and chorus, tapped in roughly; against two choruses alone, dead even.
        let chorus = (0..<4).map { (Double($0) * 3, "Chorus line \($0) of this song") }
        let off = [0.0, 0.9, -0.7, 0.8]
        var whole: [(Double, String)] = [], half: [(Double, String)] = []
        for v in 0..<3 {
            let t = 20 + 60 * Double(v)
            for k in 0..<8 { whole.append((t + 3 * Double(k), "Verse \(v) line \(k) with some words")) }
            for (k, c) in chorus.enumerated() {
                whole.append((t + 26 + c.0 + (v == 1 ? off[k] : 0), c.1))
                half.append((t + 28 + c.0, c.1))
            }
        }
        #expect(P.pick([P.lines(half), P.lines(whole)])?.count == whole.count)
        #expect(P.pick([P.lines(whole), P.lines(half)])?.count == whole.count)
    }

    @Test func aJapaneseSongWithATitleInChineseCharactersStaysJapanese() {
        // One upload as sung, one Chinese translation.
        let kana = P.lines((0..<8).map { (10 + 4 * Double($0), "夜の庭で花が\($0)回ひらく") })
        let chinese = P.lines((0..<8).map { (10 + 4 * Double($0), "夜里花园的花开了\($0)次") })
        func c(_ l: [LyricLine]) -> LyricPick.Candidate { .init(lines: l, duration: P.length) }
        #expect(P.best([c(chinese), c(kana)], title: "夜庭") == kana)
    }

    @Test func anotherSongOfNearlyTheSameNameIsNotTaken() {
        func same(_ title: String, _ artist: String, _ t: String, _ a: String) -> Bool {
            LyricPick.isSong(title: title, artist: artist, duration: 200, found: (t, a, 200))
        }
        #expect(!same("Night", "The Lanterns", "Night", "The Harbours"), "both only start with The")
        #expect(!same("Night", "John Lantern", "Night", "John Harbour"))
        #expect(!same("Night", "The Lanterns", "Night With Me", "The Lanterns"))
        #expect(same("Night", "The Lanterns & Ada Moss", "Night", "The Lanterns"))
        #expect(same("Night (feat. Ada Moss)", "The Lanterns", "Night", "Lanterns"))
        #expect(same("밤의 꽃", "비비", "Night Flower (밤의 꽃)", "BIBI"))
    }

    // MARK: What is taken out

    static func clean(_ l: [String], title: String = "", artist: String = "") -> [String] { LanguageTests.clean(l, title: title, artist: artist) }

    @Test func whoSingsEachLineOfADuetIsNoCredit() {
        let sung = ["男：夜里花园的门开了", "女：风在说你好", "合：一朵花慢慢开", "花慢慢开"]
        #expect(Self.clean(["作词：李四", "作曲：王五", "吉他手：赵六"] + sung) == sung)
        let cast = ["ADA: The garden is asleep", "MOSS: The gate is open wide", "ADA: Then we go in", "MOSS: Then we go"]
        #expect(Self.clean(["Night Flower - Ada Moss"] + cast, title: "Night Flower", artist: "Ada Moss") == cast)
        #expect(Self.clean(["We go", "She said: come home", "LRC by someone"]) == ["We go", "She said: come home"])
    }

    @Test func aLineWithTheTitleInItIsSung() {
        #expect(Self.clean(["Love, you found me again tonight", "Love me again", "We go"], title: "Love Me Again", artist: "V").count == 3)
        #expect(Self.clean(["Night Garden, oh Night Garden", "We go"], title: "Night Garden", artist: "Night Garden").count == 2)
        #expect(Self.clean(["Yeah, yeah", "We go"], title: "Yeah", artist: "Ye").count == 2)
        #expect(Self.clean(["Night Flower – The Lanterns", "We go"], title: "Night Flower", artist: "The Lanterns") == ["We go"])
        #expect(Self.clean(["The Lanterns - Night Flower (Live)", "We go"], title: "Night Flower", artist: "The Lanterns") == ["We go"])
    }

    @Test func fastEnglishKeepsItsWordTimes() {
        // Ten syllables in 0.95 s: fast, but sung. Half its words end in an e that is not.
        let w = "I came to take the whole game like a storm".split(separator: " ").map(String.init)
        let l = LyricLine(time: 10, text: w.joined(separator: " "), words: w.enumerated().map { k, x in
            LyricWord(text: x, time: 10 + 0.095 * Double(k), end: 10 + 0.095 * Double(k + 1))
        })
        #expect(LyricTidy.possible(l))
        // How long the last word is held is not known: it can't be too quick.
        #expect(LyricTidy.possible(LyricLine(time: 0, text: "Oh hallelujah", words: [
            LyricWord(text: "Oh", time: 0, end: 0.2), LyricWord(text: "hallelujah", time: 0.2)])))
    }

    @Test func secondVoicesAreNotTranslations() {
        var lines = (0..<20).map { LyricLine(time: 4 * Double($0), text: "밤의 꽃이 \($0)번 피어나요") }
        for k in [3, 7, 11, 15, 18] { lines.append(LyricLine(time: 4 * Double(k), text: "(oh my baby)")) }
        lines.sort { $0.time < $1.time }
        #expect(LyricTidy.sungOnly(lines).count == 25)
        // Two lines sung one after the other, stamped together all through the song: both are sung.
        let paired = (0..<10).flatMap { k in
            [LyricLine(time: 8 * Double(k), text: "The night is opening the garden gate \(k)"),
             LyricLine(time: 8 * Double(k), text: "And we are walking slowly to the river \(k)")]
        }
        #expect(LyricTidy.sungOnly(paired).count == 20)
        // A translation in the same letters is still one.
        let spanish = (0..<10).flatMap { k in
            [LyricLine(time: 8 * Double(k), text: "La noche abre despacio la puerta del jardín \(k)"),
             LyricLine(time: 8 * Double(k), text: "The night slowly opens the garden gate \(k)")]
        }
        #expect(LyricTidy.sungOnly(spanish).count == 10)
    }

    // MARK: Reading and drawing

    @Test func wordsBeforeTheFirstWordTimeAreKept() {
        let l = LRC.parse("[00:10.00]Hello my <00:10.60>world")[0]
        #expect(l.text == "Hello my world" && l.words.map(\.text) == ["Hello", "my", "world"])
        #expect(l.words.first?.time == 10 && abs((l.words.last?.time ?? 0) - 10.6) < 0.001)
    }

    @Test func hebrewInALineThatStartsInEnglishStillReadsFromTheRight() {
        let l = LyricLook.letters(for: LanguageTests.timed("Baby בלילה לאט now")).main
        #expect(LyricRing.leftToRight(l, 0..<l.count).map { l[$0].text }.joined() == "Baby " + String("בלילה לאט".reversed()) + " now")
    }

    @Test(arguments: ["ರಾತ್ರಿ ಹೂವು", "ညမှာ ပန်း", "រាត្រី ផ្កា"])
    func stackedLettersStayTogether(_ text: String) {
        #expect(LyricLook.letters(for: LanguageTests.timed(text)).main.allSatisfy { $0.time?.count ?? 1 == 1 })
    }
}

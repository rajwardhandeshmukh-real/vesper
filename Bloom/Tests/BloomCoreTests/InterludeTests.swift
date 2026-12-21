import Testing
import Foundation
@testable import BloomCore

/// The three dots that take the lyrics' place while nobody sings.
@Suite struct InterludeTests {
    // An intro of 12 s, two lines close together, a 20 s instrumental break, a last line, then an outro.
    let lines = LRC.timed(LRC.parse("""
    [00:12.00]First words of the song
    [00:15.00]and the second line
    [00:40.00]After the break
    [00:44.00]♪
    """))
    let duration = 70.0

    @Test func dotsBeforeTheFirstWords() {
        let g = Interlude.gap(at: 3, in: lines, duration: duration)
        #expect(g == Interlude.Gap(start: 0, end: 12))
    }

    @Test func noDotsWhileSinging() {
        #expect(Interlude.gap(at: 13, in: lines, duration: duration) == nil)
        #expect(Interlude.gap(at: 15.5, in: lines, duration: duration) == nil)
        // Lines four seconds apart are one verse, not a break.
        #expect(Interlude.gaps(in: lines, duration: duration).filter { $0.start > 12 && $0.end <= 15 }.isEmpty)
    }

    @Test func dotsInTheInstrumentalBreak() throws {
        let g = try #require(Interlude.gap(at: 30, in: lines, duration: duration))
        #expect(g.end == 40)
        #expect(g.start > 16 && g.start < 21)          // once the second line has faded away
    }

    @Test func symbolsAreNotWords() {
        #expect(!LRC.timed(lines).contains { $0.text == "♪" })
        // So after "After the break" the outro runs on: no words are coming, and the dots stay dim.
        let outro = Interlude.gaps(in: lines, duration: duration).last
        #expect(outro?.end == .infinity)
        #expect(outro.map { g in (0..<Interlude.dots).allSatisfy { Interlude.light($0, in: g, at: duration - 1) == 0 } } == true)
    }

    @Test func noDotsForAShortOutro() {
        // The last line fades a moment before the song ends: no dots for that moment.
        let close = LRC.timed(LRC.parse("[00:10.00]Only words\n[00:20.00]Last words"))
        #expect(Interlude.gaps(in: close, duration: 24).allSatisfy { $0.end.isFinite })
    }

    @Test func noWordsMeansTheWholeSong() {
        // The dots stay all song, and stay dim: no words are coming.
        #expect(Interlude.gaps(in: [], duration: 200) == [Interlude.Gap(start: 0, end: .infinity)])
        // Not knowing how long the song is, the dots stay, dim.
        let g = Interlude.Gap(start: 0, end: .infinity)
        #expect(Interlude.gaps(in: [], duration: 0) == [g])
        #expect((0..<Interlude.dots).allSatisfy { Interlude.light($0, in: g, at: 500) == 0 })
    }

    @Test func everyDotIsLitWhenTheWordsStart() {
        let all = 0..<Interlude.dots
        for g in Interlude.gaps(in: lines, duration: duration) where g.end.isFinite {
            #expect(all.allSatisfy { Interlude.light($0, in: g, at: g.start + 0.5) == 0 }, "all dim as they appear")
            #expect(all.allSatisfy { Interlude.light($0, in: g, at: g.end - LyricStage.lead) == 1 },
                    "all lit before the first line slides in")
            // One after another: each is fully lit before the next begins.
            for k in all.dropLast() {
                let next = stride(from: g.start, through: g.end, by: 0.01).first { Interlude.light(k + 1, in: g, at: $0) > 0 }!
                #expect(Interlude.light(k, in: g, at: next) > 0.99)
            }
            // Slowly, across the whole quiet: halfway through, the first is lit and the last still dark.
            let half = (g.start + g.end) / 2
            #expect(Interlude.light(0, in: g, at: half) == 1 && Interlude.light(2, in: g, at: half) == 0)
            // And a lit dot never dims again.
            for k in all {
                let path = stride(from: g.start, through: g.end, by: 0.05).map { Interlude.light(k, in: g, at: $0) }
                #expect(zip(path, path.dropFirst()).allSatisfy { $1 >= $0 })
            }
        }
    }
}

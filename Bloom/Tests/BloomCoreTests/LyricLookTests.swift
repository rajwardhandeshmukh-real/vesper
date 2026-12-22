import Testing
import Foundation
@testable import BloomCore

/// How each letter of a line looks at each moment: lit by a wipe, swelled while held, raised in and let
/// fall. Every line here is made up.
@Suite struct LyricLookTests {
    /// "Stay with me", "me" held for 2.2 s, then a quick "go".
    let line = Voices.prepare([LyricLine(time: 10, text: "Stay with me go", end: 13, words: [
        LyricWord(text: "Stay", time: 10, end: 10.2),
        LyricWord(text: "with", time: 10.2, end: 10.4),
        LyricWord(text: "me", time: 10.4, end: 12.6),
        LyricWord(text: "go", time: 12.6, end: 12.75),
    ])])[0]

    func lit(_ l: LyricLine) -> [LetterTime] { LyricLook.letters(for: l).main.compactMap(\.time) }
    let exitAt = 14.0, spread = 0.2

    func state(_ lt: LetterTime, _ t: Double, pulse: Double = 0) -> LetterState {
        LyricLook.state(lt, at: t, exitAt: exitAt, spread: spread, pulse: pulse)
    }

    @Test func theWipeRunsOverTheWord() {
        let me = lit(line).filter { $0.word == 2 }
        #expect(me.count == 2)
        let m = me[0], e = me[1]
        #expect(state(m, m.start - 0.01).fill == 0)
        #expect(state(m, m.start + m.span).fill == 1)
        // The light runs on from one letter into the next, and only forwards.
        #expect(abs(e.start - (m.start + m.span)) < 1e-9)
        var last = 0.0
        for k in 0...100 {
            let f = state(e, e.start + e.span * Double(k) / 100).fill
            #expect(f >= last)
            last = f
        }
        #expect(last == 1)
        // A held word is lit across most of the time it is held.
        #expect(e.start + e.span > 10.4 + 2.2 * 0.8)
    }

    @Test func heldNotesSwellAndSettle() {
        let me = lit(line).filter { $0.word == 2 }
        let mid = state(me[0], 11.5)
        #expect(mid.swell > 1.03 && mid.swell <= 1.07)
        #expect(state(me[0], 12.6 + 0.5).swell == 1)
        #expect(mid.spread < 0)
        #expect(state(me[1], 11.5).spread > 0)
        #expect(abs(mid.spread) <= 0.14)
        // A quick word next to it does not swell as if held.
        #expect(lit(line).filter { $0.word == 0 }.allSatisfy { state($0, 10.1).swell <= 1.04 })
    }

    @Test func quickWordsSnap() {
        let go = lit(line).filter { $0.word == 3 }
        #expect(go.allSatisfy { $0.quick })
        let peak = stride(from: 12.6, through: 12.9, by: 1.0 / 240).map { state(go[0], $0).swell }.max()!
        #expect(peak > 1.01 && peak <= 1.04)
        #expect(state(go[0], 12.6 + 0.25).swell == 1)
    }

    @Test func lettersRiseInOneAfterAnother() {
        let all = lit(line)
        let a = all[0], f = all[5]
        #expect(f.appear > a.appear)
        #expect(state(f, a.appear + 0.1).opacity < state(a, a.appear + 0.1).opacity)
        #expect(state(a, a.appear - 0.01).opacity == 0)
        let t = a.appear + 0.75
        #expect(all.allSatisfy { state($0, t).opacity == 1 })
        #expect(all.allSatisfy { state($0, t).dy == 0 && state($0, t).blur == 0 })
        #expect(a.appear == 10 - LyricStage.lead)
    }

    @Test func saidLettersFallAndFadeFully() {
        let all = lit(line)
        for lt in [all.first!, all.last!] {
            var last = state(lt, exitAt - 0.1)
            #expect(last.opacity == 1)
            var t = exitAt - 0.1
            while t < exitAt + spread + LyricStage.leave + 0.1 {
                t += 1.0 / 60
                let s = state(lt, t)
                #expect(abs(s.opacity - last.opacity) <= 0.08)
                #expect(s.dy >= last.dy - 1e-9)
                last = s
            }
            #expect(state(lt, exitAt + spread + LyricStage.leave).opacity == 0)
            #expect(last.dy > 20)
        }
        // They go in the order they were sung.
        #expect(state(all.first!, exitAt + 0.3).opacity < state(all.last!, exitAt + 0.3).opacity)
    }

    @Test func theGlowBrightensOnTheBeat() {
        let me = lit(line).filter { $0.word == 2 }[0]
        let calm = state(me, 11.5, pulse: 0).glow, beat = state(me, 11.5, pulse: 1).glow
        #expect(calm > 0.5)
        #expect(beat > calm && beat <= calm * 1.25)
        // Unsung letters do not glow.
        #expect(state(me, 10).glow == 0)
    }

    @Test func theSecondVoiceComesInWhenItIsAboutToBeSung() {
        let l = Voices.prepare(LRC.timed(LRC.parse("[00:10.00]Light me up\n[00:12.00](light me up)\n[00:30.00]Later")))[0]
        let parts = LyricLook.letters(for: l)
        let echo = parts.backing.compactMap(\.time)
        #expect(echo.allSatisfy { $0.voice == 1 })
        #expect(abs(echo[0].appear - (12 - LyricStage.lead)) < 1e-9)
        #expect(parts.main.compactMap(\.time).allSatisfy { $0.voice == 0 })
        // It falls after the main line's letters: it was sung after them.
        #expect(echo[0].order > parts.main.compactMap(\.time).last!.order)
        #expect(echo.last!.total == parts.main.compactMap(\.time).count + echo.count)
    }

    @Test func sizesFollowTheWords() {
        let l = Voices.prepare(LRC.timed(LRC.parse("""
        [00:02.00]walking slowly down the road at night
        [00:06.00]thinking about the things you told me
        [00:10.00]I said NO
        """)))[2]
        let letters = LyricLook.letters(for: l).main
        #expect(letters.first { $0.text == "N" }!.size >= 1.18)
        #expect(letters.first { $0.text == "s" }!.size == 1)
    }

    @Test func coloursComeFromTheAlbum() {
        let blue = LyricLook.colours([RGB(hex: 0x1565C0), RGB(hex: 0x101010), RGB(hex: 0x808080)])
        #expect(abs(blue.main.hsb.h - RGB(hex: 0x1565C0).hsb.h) < 0.02)
        #expect(blue.main.hsb.b >= 0.94)
        let grey = LyricLook.colours([RGB(hex: 0x808080), RGB(hex: 0x202020), RGB(hex: 0xEEEEEE)])
        #expect(grey.main == LyricLook.rose)
        #expect(grey.second == LyricLook.blush)
        let two = LyricLook.colours([RGB(hex: 0xD32F2F), RGB(hex: 0x1976D2)])
        let d = abs(two.main.hsb.h - two.second.hsb.h)
        #expect(min(d, 1 - d) > 0.2)
    }
}

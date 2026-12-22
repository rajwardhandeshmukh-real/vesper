import Testing
import Foundation
import SwiftUI
import CoreGraphics
@testable import BloomCore

/// How each letter of a line looks at each moment: lit by a wipe, swelled while held, raised in and
/// drifting up into light as it goes. Every line here is made up.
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

    @Test func saidLettersDriftUpAndFade() {
        let all = lit(line)
        for lt in [all.first!, all.last!] {
            var last = state(lt, exitAt - 0.1)
            #expect(last.opacity == 1 && last.away == 0 && last.lift == 0)
            var t = exitAt - 0.1
            while t < exitAt + spread + LyricStage.leave + 0.1 {
                t += 1.0 / 60
                let s = state(lt, t)
                #expect(abs(s.opacity - last.opacity) <= 0.08)
                #expect(s.dy == 0)
                #expect(s.lift >= last.lift)                    // it only ever drifts up
                last = s
            }
            #expect(state(lt, exitAt + spread + LyricStage.leave).opacity == 0)
            #expect(abs(last.lift - LyricLook.driftUp) < 1e-9)
        }
        // They go in the order they were sung.
        #expect(state(all.first!, exitAt + 0.3).opacity < state(all.last!, exitAt + 0.3).opacity)
    }

    @Test func theFlareComesEarlyAndGoes() {
        #expect(LyricLook.flare(0) == 0)
        let steps = stride(from: 0.0, through: 1, by: 0.01).map { ($0, LyricLook.flare($0)) }
        let most = steps.max { $0.1 < $1.1 }!
        #expect(most.1 >= 0.9 && most.0 < 0.45)
        #expect(steps.filter { $0.0 >= 2.0 / 3 + 1e-9 }.allSatisfy { $0.1 < 1e-9 })
        #expect(LyricLook.grow(0) == 1)
        #expect(LyricLook.grow(1) >= 1.06 && LyricLook.grow(1) <= 1.1)
    }

    @Test func aWordSungAsItsLineGoesEasesIntoItsFlare() {
        // A fast line: its last word ("go", 12.6) is sung after its letters have started to go. Its
        // flare must come up with its singing, as a glow does, not snap on in a frame.
        let g = lit(line).filter { $0.word == 3 }[0]
        let early = 12.4
        #expect(LyricLook.state(g, at: g.start, exitAt: early, spread: 0, pulse: 0).flare < 0.05)
        var last = 0.0
        for t in stride(from: g.start, through: g.start + 0.3, by: 1.0 / 60) {
            let f = LyricLook.state(g, at: t, exitAt: early, spread: 0, pulse: 0).flare
            #expect(f - last <= 0.25, "jump at \(t)")
            last = f
        }
    }

    @Test func aLetterStillRisingInFlaresOnlyAsFarAsItHasComeIn() {
        // A line gone almost as soon as it came: its first letter is sung, and its line goes, while it
        // is still rising into place. Its flare comes in with it, never brighter than it shows.
        var lt = lit(line)[0]                                   // sung from 10
        lt.appear = 10.1
        let t = 10.3
        let s = LyricLook.state(lt, at: t, exitAt: 10.15, spread: 0, pulse: 0)
        let cameIn = LyricStage.smooth((t - lt.appear) / LyricLook.riseTime)
        #expect(cameIn < 0.5)
        #expect(s.flare > 0)
        #expect(s.flare <= 0.95 * cameIn + 1e-9)
    }

    @Test func aGoingLetterKeepsItsSwellAndGlow() {
        // The ride ring scales and lights its letters by `swell` and `glow`, and slides its lines out its
        // own way: going, they must not change there. (The flat view drifts, grows and flares them.)
        let stay = lit(line)[0]
        for t in stride(from: exitAt, through: exitAt + spread + LyricStage.leave, by: 0.05) {
            #expect(state(stay, t).swell == 1)
            #expect(state(stay, t).glow == LyricLook.state(stay, at: t, exitAt: .infinity, spread: spread, pulse: 0).glow)
        }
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

/// The lyrics view as drawn: louder words really are bigger, and the second voice sits smaller under
/// the line.
@MainActor @Suite struct LyricRenderTests {
    /// Rows and columns of bright (lit, white) pixels in a render of `line` once it has all been sung.
    func render(_ line: LyricLine, at t: Double) throws -> (rows: [Int], cols: [Int], width: Int) {
        let view = LyricLineView(line: line, time: t, exitAt: .infinity, spread: 0, scale: 1,
                                 colours: (.pink, .blue), pulse: 0)
            .frame(width: 900, height: 400, alignment: .topLeading)
            .background(Color.black)
        let r = ImageRenderer(content: view)
        r.scale = 1
        let img = try #require(r.cgImage)
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var rows: [Int] = [], cols = Set<Int>()
        for y in 0..<h {
            var any = false
            for x in 0..<w {
                let i = (y * w + x) * 4
                if px[i] > 190, px[i + 1] > 190, px[i + 2] > 190 { any = true; cols.insert(x) }
            }
            if any { rows.append(y) }
        }
        return (rows, cols.sorted(), w)
    }

    /// How many pixels of a render are mostly the colour `red`-ish: a glow in pure red.
    func reddish(_ line: LyricLine, at t: Double) throws -> Int {
        let view = LyricLineView(line: line, time: t, exitAt: .infinity, spread: 0, scale: 1,
                                 colours: (Color(red: 1, green: 0, blue: 0), .blue), pulse: 0)
            .frame(width: 900, height: 400, alignment: .topLeading)
            .background(Color.black)
        let r = ImageRenderer(content: view)
        r.scale = 1
        let img = try #require(r.cgImage)
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for i in stride(from: 0, to: px.count, by: 4) where Int(px[i]) > 60 && Int(px[i]) > 2 * Int(px[i + 1]) + 20 { n += 1 }
        return n
    }

    @Test func aWordGlowsInItsColourWhileSung() throws {
        let line = word("NO", loud: 1)
        let sounding = try reddish(line, at: 10.3), after = try reddish(line, at: 12)
        // About 240 pixels when it glows; none when the glow was lost (two shadows stacked on the
        // grain fill, or the dark shadow drawn over it).
        #expect(sounding > 120)
        #expect(after < sounding / 10)
    }

    @Test func aSaidLineDriftsUpIntoLight() throws {
        let line = word("NO", loud: 1)                          // sung 10 to 10.5
        func frame(_ t: Double) throws -> (px: [UInt8], w: Int, h: Int) {
            try pixels(LyricLineView(line: line, time: t, exitAt: 13, spread: 0, scale: 1,
                                     colours: (Color(red: 1, green: 0, blue: 0), .blue), pulse: 0)
                .padding(.top, 150)
                .frame(width: 900, height: 400, alignment: .topLeading)
                .background(Color.black))
        }
        func reddish(_ r: (px: [UInt8], w: Int, h: Int)) -> Int {
            var n = 0
            for i in stride(from: 0, to: r.px.count, by: 4) {
                let red = Int(r.px[i]), green = Int(r.px[i + 1])
                if red > 60, red > 2 * green + 20 { n += 1 }
            }
            return n
        }
        func top(_ r: (px: [UInt8], w: Int, h: Int)) throws -> Int {       // the first row of the letters
            try #require(stride(from: 0, to: r.px.count, by: 4)
                .first { r.px[$0] > 120 && r.px[$0 + 1] > 120 && r.px[$0 + 2] > 120 }) / 4 / r.w
        }
        let still = try frame(12.5), going = try frame(13.3)
        #expect(reddish(still) < 10)
        // Early in going, the letters flare in the album colour as they drift up, about as brightly as
        // a sung word glows, and for a while: not dimmed by the letters fading.
        let sung = reddish(try pixels(LyricLineView(line: line, time: 10.3, exitAt: .infinity, spread: 0, scale: 1,
                                                    colours: (Color(red: 1, green: 0, blue: 0), .blue), pulse: 0)
            .padding(.top, 150).frame(width: 900, height: 400, alignment: .topLeading).background(Color.black)))
        #expect(reddish(going) * 2 > sung)
        for t in [13.2, 13.4] { #expect(reddish(try frame(t)) > 100, "flare at \(t)") }
        #expect(try top(going) < top(still))
    }

    /// Pixels mostly pure red, and mostly pure blue: the two voices' glows.
    func glows(_ r: (px: [UInt8], w: Int, h: Int)) -> (red: Int, blue: Int) {
        var red = 0, blue = 0
        for i in stride(from: 0, to: r.px.count, by: 4) {
            let R = Int(r.px[i]), G = Int(r.px[i + 1]), B = Int(r.px[i + 2])
            if R > 60, R > 2 * G + 20, R > B + 20 { red += 1 }
            if B > 60, B > 2 * G + 20, B > R + 20 { blue += 1 }
        }
        return (red, blue)
    }

    func going(_ line: LyricLine, at t: Double) throws -> (px: [UInt8], w: Int, h: Int) {
        try pixels(LyricLineView(line: line, time: t, exitAt: 13, spread: 0, scale: 1,
                                 colours: (Color(red: 1, green: 0, blue: 0), Color(red: 0, green: 0, blue: 1)), pulse: 0)
            .padding(.top, 150).frame(width: 900, height: 400, alignment: .topLeading).background(Color.black))
    }

    @Test func aWordNeverReachedDoesNotFlare() throws {
        // "WAY" is not sung before the line goes: only "NO" flares, as brightly as it does alone.
        let no = word("NO", loud: 1)
        let noWay = LyricLine(time: 10, text: "NO WAY", end: 20.6, words: [
            LyricWord(text: "NO", time: 10, end: 10.5), LyricWord(text: "WAY", time: 20, end: 20.5)])
        for t in [13.2, 13.3] {
            let alone = glows(try going(no, at: t)).red, both = glows(try going(noWay, at: t)).red
            #expect(alone > 500)
            #expect(abs(both - alone) < 60, "at \(t): \(both) with WAY, \(alone) without")
        }
    }

    @Test func theSecondVoiceFlaresInItsOwnColour() throws {
        let line = LyricLine(time: 10, text: "NO", end: 11.2, words: [LyricWord(text: "NO", time: 10, end: 10.5)],
                             backing: [LyricWord(text: "yes", time: 10.5, end: 11.0)])
        #expect(glows(try going(line, at: 12.8)).blue < 5)      // sung and settled, not yet going
        let flare = try [13.2, 13.3].map { glows(try going(line, at: $0)).blue }.max()!
        #expect(flare > 30)                                     // about as much as its sung glow (~65)
    }

    @Test func aDriftingWordStaysInsideItsDrawingArea() throws {
        // In the app a voice is drawn only within its text and the renderer's `displayPadding`: light
        // beyond that is cut off with a hard edge. Rendered offscreen, as here, nothing is cut, so
        // measure instead: as the loudest word drifts up and flares, how far its light reaches above
        // the letters' top at rest must be within the room the renderer keeps above the text.
        let line = LyricLine(time: 10, text: "NO", end: 10.6,
                             words: [LyricWord(text: "NO", time: 10, end: 10.5, loud: Voices.loudest)])
        for scale in [1.0, 2.0] {
            func highest(_ t: Double) throws -> Int? {
                let r = try pixels(LyricLineView(line: line, time: t, exitAt: 13, spread: 0, scale: scale,
                                                 colours: (.pink, .blue), pulse: 0)
                    .padding(.top, 400).frame(width: 1400, height: 900, alignment: .topLeading).background(Color.black))
                return (0..<r.h).first { y in
                    (0..<r.w).contains { x in let i = (y * r.w + x) * 4; return max(r.px[i], r.px[i + 1], r.px[i + 2]) > 2 }
                }
            }
            let rest = try #require(try highest(12))               // sung and settled, not yet going
            var reach = 0
            for t in stride(from: 13.0, through: 14.0, by: 1.0 / 15) {
                if let y = try highest(t) { reach = max(reach, rest - y) }
            }
            // The room above a short line's main voice (52 points at scale 1); the text is drawn 1.1 tall.
            let room = SungTextRenderer(time: 0, exitAt: 0, spread: 0, glow: .pink, pulse: 0,
                                        scale: scale, size: 52 * scale).displayPadding.top
            #expect(reach > 0)
            #expect(Double(reach) / 1.1 <= Double(room), "scale \(scale): the light reaches \(reach) px up, the room is \(room)")
        }
    }

    @Test func litDotsGlowInTheSameColour() throws {
        let gap = Interlude.Gap(start: 0, end: 20)
        let view = Canvas { g, size in
            Interlude.draw(&g, size: size, gap: gap, clock: LyricClock(19.4), pulse: 0, scale: 1, glow: Color(red: 1, green: 0, blue: 0))
        }
        .frame(width: 300, height: 120).background(Color.black)
        let r = ImageRenderer(content: view)
        r.scale = 1
        let img = try #require(r.cgImage)
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for i in stride(from: 0, to: px.count, by: 4) where Int(px[i]) > 60 && Int(px[i]) > 2 * Int(px[i + 1]) + 20 { n += 1 }
        #expect(n > 100)
    }

    /// Runs of consecutive rows (bands of text).
    func bands(_ rows: [Int]) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for r in rows {
            if let last = out.last, r <= last.upperBound + 2 { out[out.count - 1] = last.lowerBound...r } else { out.append(r...r) }
        }
        return out
    }

    func word(_ text: String, loud: Double) -> LyricLine {
        LyricLine(time: 10, text: text, end: 10.6, words: [LyricWord(text: text, time: 10, end: 10.5, loud: loud)])
    }

    @Test func aLouderWordIsDrawnBigger() throws {
        let normal = try render(word("NO", loud: 1), at: 12)
        let loud = try render(word("NO", loud: 1.3), at: 12)
        let hn = Double(try #require(normal.rows.last) - normal.rows[0])
        let hl = Double(try #require(loud.rows.last) - loud.rows[0])
        #expect(hn > 20)
        #expect(hl >= hn * 1.15)
        #expect(Double(loud.cols.count) >= Double(normal.cols.count) * 1.15)
    }

    @Test func theSecondVoiceSitsSmallerUnderTheLine() throws {
        let line = Voices.prepare(LRC.timed(LRC.parse("[00:10.00]Here we go (far away)\n[00:30.00]Later")))[0]
        #expect(!line.backing.isEmpty)
        let r = try render(line, at: 14)
        let b = bands(r.rows)
        #expect(b.count == 2)
        guard b.count == 2 else { return }
        #expect(b[1].lowerBound > b[0].upperBound)
        #expect(Double(b[1].count) < 0.7 * Double(b[0].count))
    }

    // MARK: The ring round the flower, riding a dragon

    /// The RGBA pixels of a render.
    func pixels(_ view: some View) throws -> (px: [UInt8], w: Int, h: Int) {
        let r = ImageRenderer(content: view)
        r.scale = 1
        let img = try #require(r.cgImage)
        let w = img.width, h = img.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try #require(CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (px, w, h)
    }

    /// At 1000 × 700 this frame puts the ring's oval at (500, 350), 176 wide, 128 up and 129 down.
    static let ride = BloomScene.RideFrame(amount: 1, centre: .zero, reach: SIMD3(0.45, 0.3, 0.3))

    func ring(_ lines: [LyricLine], at t: Double) throws -> (px: [UInt8], w: Int, h: Int) {
        try pixels(Canvas { g, size in
            LyricRing.draw(&g, size: size, lines: lines, time: t, frame: Self.ride, scale: 1,
                           palette: [RGB(1, 0, 0), RGB(0, 0, 1)])        // a red glow, and blue for the second voice
        }
        .frame(width: 1000, height: 700).background(Color.black))
    }

    /// Bright pixels inside the ring's oval, and outside it.
    func brightInsideAndOut(_ r: (px: [UInt8], w: Int, h: Int)) -> (inside: Int, outside: Int) {
        var inside = 0, outside = 0
        for y in 0..<r.h {
            for x in 0..<r.w {
                let i = (y * r.w + x) * 4
                guard r.px[i] > 190, r.px[i + 1] > 190, r.px[i + 2] > 190 else { continue }
                let dx = (Double(x) - 500) / 176, dy = (Double(y) - 350) / (y < 350 ? 128 : 129)
                if dx * dx + dy * dy < 0.97 { inside += 1 } else { outside += 1 }
            }
        }
        return (inside, outside)
    }

    func duet(backing: Bool) -> [LyricLine] {
        let words = [LyricWord(text: "Light", time: 10, end: 10.4), LyricWord(text: "me", time: 10.4, end: 10.8),
                     LyricWord(text: "up", time: 10.8, end: 12.6)]
        let second = backing ? [LyricWord(text: "evening", time: 11.2, end: 11.8)] : []
        return [LyricLine(time: 10, text: "Light me up", end: 13, words: words, backing: second),
                LyricLine(time: 30, text: "Later", end: 32)]
    }

    /// The words round the flower stay clear of the song's title and artist above them, whatever the
    /// window, with a notch or without, even when the bloom fills the view and the words are the loudest.
    @Test(arguments: [(1470.0, 956.0, 38.0), (1512, 982, 33), (1280, 832, 38), (1400, 860, 0), (900, 560, 0),
                      (900, 1300, 0), (1920, 1080, 0), (2560, 1440, 0)])
    func theRingStaysBelowTheTitle(_ w: Double, _ h: Double, _ notch: Double) throws {
        let size = CGSize(width: w, height: h), scale = RootView.scale(for: size)
        let m = NowPlayingModel()
        m.setSong(id: "x", title: "Sample (gj) Song", artist: "Sample Artist, Qj", album: "", palette: [], duration: 60)
        m.topInset = notch
        func rows(_ v: some View) throws -> ClosedRange<Int> {
            let r = try pixels(v.frame(width: w, height: h, alignment: .top).background(Color.black))
            let bright = (0..<r.h).filter { y in (0..<r.w).contains { r.px[(y * r.w + $0) * 4] > 110 } }
            return try #require(bright.first)...(try #require(bright.last))
        }
        let title = try rows(RideTitle(model: m, scale: scale))
        let loud = [("Étoiles", 10.0, 10.4), ("ÅBLAZE", 10.4, 13.0), ("tonight", 13.0, 13.4)].map {
            LyricWord(text: $0.0, time: $0.1, end: $0.2, loud: Voices.loudest)
        }
        for up in [0.3, 0.6, 0.95] as [Float] {
            let frame = BloomScene.RideFrame(amount: 1, centre: SIMD2(0, 0.07), reach: SIMD3(0.8, up, 0.7))
            let words = try rows(Canvas { g, s in
                LyricRing.draw(&g, size: s, lines: [LyricLine(time: 10, text: "Étoiles ÅBLAZE tonight", end: 14, words: loud)],
                               time: 12.8, frame: frame, scale: scale, topInset: notch)
            })
            #expect(Double(words.lowerBound - title.upperBound) >= 5 * scale,
                    "the words start at \(words.lowerBound), the title ends at \(title.upperBound)")
            #expect(words.upperBound < Int(h * 0.75))
        }
    }

    @Test func theSecondVoiceRunsRoundInsideTheRing() throws {
        // Both sung and still up (the main voice holds its last word to 12.6).
        let alone = brightInsideAndOut(try ring(duet(backing: false), at: 12.5))
        let both = brightInsideAndOut(try ring(duet(backing: true), at: 12.5))
        #expect(alone.outside > 200)                 // the main voice, round the outside of the oval
        #expect(alone.inside < 10)
        #expect(both.inside > 60)                    // the second voice, inside it
        #expect(abs(both.outside - alone.outside) < alone.outside / 10)
    }

    @Test func theRingGlowsInTheAlbumColourWhileSung() throws {
        func red(at t: Double) throws -> Int {
            let line = LyricLine(time: 10, text: "NO more", end: 15,
                                 words: [LyricWord(text: "NO", time: 10, end: 10.5), LyricWord(text: "more", time: 14, end: 14.5)])
            let r = try ring([line], at: t)
            var n = 0
            for i in stride(from: 0, to: r.px.count, by: 4) where Int(r.px[i]) > 60 && Int(r.px[i]) > 2 * Int(r.px[i + 1]) + 20 { n += 1 }
            return n
        }
        let sounding = try red(at: 10.3), after = try red(at: 12.5)
        // About 80 pixels at the ring's 29 points (the flat view's 240 at 52, for the smaller letters);
        // none when the glow was sized for the big letters and spread too thin to see.
        #expect(sounding > 40)
        #expect(after < sounding / 10)
    }

    @Test func aLouderWordIsBiggerOnTheRing() throws {
        func lit(_ loud: Double) throws -> Int {
            let line = LyricLine(time: 10, text: "NO", end: 10.6, words: [LyricWord(text: "NO", time: 10, end: 10.5, loud: loud)])
            let b = brightInsideAndOut(try ring([line], at: 10.9))
            return b.inside + b.outside
        }
        let normal = try lit(1), loud = try lit(1.3)
        #expect(normal > 100)
        #expect(Double(loud) > 1.4 * Double(normal))
    }

    /// Bright pixels of the line "NO more" while "NO" glows (10.45) and once its glow has gone (11.6).
    @Test func aGlowingWordIsNoBolderThanALitOne() throws {
        let line = LyricLine(time: 10, text: "NO more", end: 15,
                             words: [LyricWord(text: "NO", time: 10, end: 10.5), LyricWord(text: "more", time: 14, end: 14.5)])
        func flat(_ t: Double) throws -> Int {
            let r = try pixels(LyricLineView(line: line, time: t, exitAt: .infinity, spread: 0, scale: 1,
                                             colours: (.pink, .blue), pulse: 0)
                .frame(width: 900, height: 400, alignment: .topLeading).background(Color.black))
            return stride(from: 0, to: r.px.count, by: 4).filter { r.px[$0] > 190 && r.px[$0 + 1] > 190 && r.px[$0 + 2] > 190 }.count
        }
        func round(_ t: Double) throws -> Int {
            let b = brightInsideAndOut(try ring([line], at: t))
            return b.inside + b.outside
        }
        let flatGlowing = try flat(10.45), flatLit = try flat(11.6)
        let ringGlowing = try round(10.45), ringLit = try round(11.6)
        #expect(flatLit > 200 && ringLit > 100)
        #expect(Double(flatGlowing) < 1.08 * Double(flatLit))
        #expect(Double(ringGlowing) < 1.08 * Double(ringLit))
    }

    @Test func aWordLightsOnlyAsFarAsItIsSung() throws {
        let line = word("NO", loud: 1)
        let all = try render(line, at: 12)                   // N and O lit
        let half = try render(line, at: 10.2)                // N lit, O not yet
        let left = try #require(all.cols.first), right = try #require(all.cols.last)
        let lit = try #require(half.cols.last)
        #expect(lit < left + (right - left) * 6 / 10)
    }

    @Test func unsungLettersAreDim() throws {
        let line = word("NO", loud: 1)
        #expect(try render(line, at: 9.9).rows.isEmpty)        // not yet lit: dim, never bright
        #expect(try !render(line, at: 12).rows.isEmpty)
    }
}

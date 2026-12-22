import Testing
import Foundation
@testable import BloomCore

/// Pausing in the middle of a fade: the lines finish coming and going, the light on the words waits,
/// and playing again never makes anything jump. Every line here is made up.
@MainActor @Suite struct PauseTests {
    static func words(_ t: Double, _ each: Double, _ text: String) -> [LyricWord] {
        text.split(separator: " ").enumerated().map { k, w in
            LyricWord(text: String(w), time: t + each * Double(k), end: t + each * Double(k + 1))
        }
    }
    static func line(_ t: Double, _ each: Double, _ text: String, backing: [LyricWord] = []) -> LyricLine {
        let w = words(t, each, text)
        return LyricLine(time: t, text: text, end: w.last!.end, words: w, backing: backing)
    }
    /// A quiet start, ordinary lines, quick ones hard on each other's heels, a second voice in two goes,
    /// a break with dots, a one-word line, a pause too short for dots, and an ending.
    static let lines: [LyricLine] = [
        line(8, 0.3, "Lanterns over the quiet water"),
        line(9.9, 0.25, "We follow every light"),
        line(11.1, 0.12, "Hey now hey"),
        line(11.6, 0.12, "Run on run"),
        line(12.1, 0.12, "Go on go"),
        line(12.6, 0.4, "Slowly the morning opens",
             backing: words(13.0, 0.2, "so slow") + words(14.4, 0.2, "it opens")),
        line(22, 0.5, "I"),
        line(25.5, 0.3, "Carry the river home"),
    ]
    static let duration = 40.0, wall = 1_000_000.0

    func model(playingAt t: Double) -> NowPlayingModel {
        let m = NowPlayingModel()
        m.setSong(id: "made up", title: "Made Up", artist: "", album: "", palette: [], duration: Self.duration)
        m.setPosition(t, playing: true, at: Self.wall)
        m.setLyrics(Self.lines, synced: true)
        return m
    }

    /// Everything on show: each letter's opacity by line and place, and the dots'.
    func shown(_ c: LyricClock, _ lines: [LyricLine]) -> [String: Double] {
        var out: [String: Double] = [:]
        for st in LyricStage.stages(at: c, in: lines) {
            let l = LyricLook.letters(for: lines[st.index]), spread = LyricStage.leaveSpread(lines[st.index])
            for lt in (l.main + l.backing).compactMap(\.time) {
                let s = LyricLook.state(lt, at: c.song, exitAt: st.exitAt, spread: spread, pulse: 0, early: st.early)
                if s.opacity > 0 { out["\(st.index).\(lt.order)"] = s.opacity }
            }
            out["ring \(st.index)"] = st.enter * (1 - st.exit)
        }
        if let g = Interlude.gap(at: c.stage, in: lines, duration: Self.duration) {
            let p = Interlude.presence(g, at: c.stage)
            out["dots"] = p.shown * (1 - p.leave)
        }
        return out
    }

    @Test func aPauseNeverLeavesALineHalfFaded() {
        let m = model(playingAt: 0)
        let lines = m.shownLyrics
        #expect(lines.count == Self.lines.count)
        for k in 0..<Int(38 * 60) {
            let t = Double(k) / 60
            m.setPosition(t, playing: true, at: Self.wall)
            m.setPosition(t, playing: false, at: Self.wall)
            let rest = shown(m.lyricClock(at: Self.wall + 4), lines)
            let half = rest.filter { $0.value > 0.01 && $0.value < 0.95 }
            #expect(half.isEmpty, "paused at \(t): \(half.sorted { $0.key < $1.key }.prefix(4))")
            // One thing on show at most: a line, or the dots.
            let on = Set(rest.filter { $0.value > 0.01 }.keys.compactMap { $0.hasPrefix("ring") ? nil : $0.split(separator: ".")[0] })
            #expect(on.count <= 1, "paused at \(t): \(on)")
        }
    }

    @Test func theLightWaitsWhereTheSingerStopped() {
        let m = model(playingAt: 8.5)
        m.setPosition(8.5, playing: false, at: Self.wall)
        for s in [0, 0.5, 3, 600] { #expect(m.lyricClock(at: Self.wall + s).song == 8.5 + LyricStage.ahead) }
        // Nothing was fading: nothing moves, however long the pause.
        #expect(m.lyricClock(at: Self.wall + 600).early == 0)
    }

    @Test func pausingAndPlayingAgainNeverJumps() {
        let m = model(playingAt: 0)                     // one for all: each has a scene of its own
        let lines = m.shownLyrics
        var wall = Self.wall
        for start in stride(from: 7.0, through: 27, by: 0.07) {
            for length in [0.1, 0.4, 3.0] {
                wall += 100
                m.setPosition(0, playing: true, at: wall)
                m.setPosition(start, playing: true, at: wall)
                let pauseAt = wall + 0.25, playAt = pauseAt + length
                var last = shown(m.lyricClock(at: wall), lines), did = 0
                for f in 1...Int((length + 2.5) * 60) {
                    let now = wall + Double(f) / 60
                    if did == 0, now >= pauseAt { m.setPosition(m.position(at: now), playing: false, at: now); did = 1 }
                    if did == 1, now >= playAt { m.setPosition(m.position(at: now), playing: true, at: now); did = 2 }
                    let next = shown(m.lyricClock(at: now), lines)
                    let jump = Set(last.keys).union(next.keys).map { abs((next[$0] ?? 0) - (last[$0] ?? 0)) }.max() ?? 0
                    #expect(jump < 0.12, "from \(start), paused \(length) s, frame \(f): \(jump)")
                    last = next
                }
                // Caught up: one time for everything again.
                #expect(m.lyricClock(at: wall + length + 2.5).early == 0)
            }
        }
    }

    /// Music is asked every so often: a pause is noticed late and the position steps back a little.
    /// The fade goes on, once, from where it was.
    @Test func aLateReadingOfThePauseChangesNothing() {
        let m = model(playingAt: 9.6)
        let noticed = Self.wall + 0.5
        let before = m.lyricClock(at: noticed)
        m.setPosition(9.8, playing: false, at: noticed)
        #expect(abs(m.lyricClock(at: noticed).stage - before.stage) < 1e-6)
        let mid = m.lyricClock(at: noticed + 0.3).stage
        m.setPosition(9.81, playing: false, at: noticed + 0.3)
        #expect(m.lyricClock(at: noticed + 0.3).stage == mid)
        let end = m.lyricClock(at: noticed + 5).stage
        for k in 1...10 { m.setPosition(9.8, playing: false, at: noticed + Double(k)) }
        #expect(m.lyricClock(at: noticed + 20).stage == end)
    }

    @Test func movingInAPauseStartsAfresh() {
        let m = model(playingAt: 9.7)
        m.setPosition(9.7, playing: false, at: Self.wall)
        #expect(m.lyricClock(at: Self.wall + 5).early > 0.3)
        m.setPosition(26, playing: false, at: Self.wall + 5)
        #expect(LyricStage.stages(at: m.lyricClock(at: Self.wall + 9), in: m.shownLyrics).map(\.index) == [7])
        m.setPosition(8.6, playing: false, at: Self.wall + 10)
        #expect(LyricStage.stages(at: m.lyricClock(at: Self.wall + 14), in: m.shownLyrics).map(\.index) == [0])
    }

    /// Paused as one line goes and the next comes in: only the new one stays.
    @Test func onlyTheNewLineStays() {
        let m = model(playingAt: 9.95)
        let lines = m.shownLyrics
        #expect(LyricStage.stages(at: m.lyricClock(at: Self.wall), in: lines).map(\.index) == [0, 1])
        m.setPosition(9.95, playing: false, at: Self.wall)
        let rest = m.lyricClock(at: Self.wall + 2)
        #expect(LyricStage.stages(at: rest, in: lines).map(\.index) == [1])
        #expect(shown(rest, lines).filter { !$0.key.hasPrefix("ring") }.allSatisfy { $0.value > 0.95 })
    }
}

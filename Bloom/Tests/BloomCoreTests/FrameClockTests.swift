import Testing
import Foundation
@testable import BloomCore

/// Motion moves by whole screen refreshes, however unevenly the frames are asked for.
@Suite struct FrameClockTests {
    /// Steps for frames asked for at these times.
    func steps(_ times: [Double]) -> [Double] {
        var c = FrameClock()
        return times.map { c.step(at: $0) }
    }

    @Test func wobblyCallbacksStillStepEvenly() {
        var rng = SplitMix64(seed: 7)
        let times = (0..<600).map { 100 + Double($0) / 60 + Double(rng.range(-0.004, 0.004)) }
        let s = steps(times).dropFirst(60)
        #expect(s.allSatisfy { abs($0 - 1.0 / 60) < 0.0006 }, "uneven: \(s.min()!) … \(s.max()!)")
        #expect(abs(s.reduce(0, +) - 540.0 / 60) < 0.03, "and keeps real time: \(s.reduce(0, +))")
    }

    @Test func aMissedRefreshIsMadeUpAtOnce() {
        var times = (0..<200).map { 5 + Double($0) / 60 }
        for i in 120..<200 { times[i] += 1.0 / 60 }                     // frame 120 comes one refresh late
        let s = steps(times)
        #expect(abs(s[120] - 2.0 / 60) < 0.0005, "the late frame moves by two refreshes: \(s[120])")
        #expect(s[121...].allSatisfy { abs($0 - 1.0 / 60) < 0.0005 }, "and the ones after by one")
    }

    @Test func aFasterScreenIsLearntQuickly() {
        let s = steps((0..<200).map { 5 + Double($0) / 120 })
        #expect(s[30...].allSatisfy { abs($0 - 1.0 / 120) < 0.0003 })
    }

    @Test func aSlowSpellAtHalfSpeedKeepsRealTime() {
        var t = 5.0, times: [Double] = []
        for i in 0..<400 { times.append(t); t += (i > 100 && i < 250) ? 2.0 / 60 : 1.0 / 60 }
        let s = steps(times)
        #expect(abs(s[1...].reduce(0, +) - (times.last! - times[0])) < 0.05)
        #expect(s.allSatisfy { $0 > 0 })
    }

    @Test func aLongStallIsTakenAsItCame() {
        var times = (0..<100).map { 5 + Double($0) / 60 }
        for i in 50..<100 { times[i] += 3 }
        let s = steps(times)
        #expect(abs(s[50] - 3) < 0.05)
        #expect(s[51...].allSatisfy { abs($0 - 1.0 / 60) < 0.0005 })
    }

    @Test(arguments: [50.0, 75.0, 90.0, 144.0]) func anyScreenIsLearntInHalfASecond(_ rate: Double) {
        let s = steps((0..<400).map { 5 + Double($0) / rate })
        #expect(s[(Int(rate) / 2)...].allSatisfy { abs($0 - 1 / rate) < 0.0004 }, "\(rate) Hz: \(s[(Int(rate) / 2)...].max()!)")
    }
}

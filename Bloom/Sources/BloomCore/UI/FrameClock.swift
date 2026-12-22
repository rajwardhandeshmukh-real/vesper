import Foundation

/// How far to move the scene for each frame. A frame is on screen for a whole number of the display's
/// refreshes, but the moment SceneKit asks for it wobbles by a few milliseconds. So motion is stepped by
/// whole refreshes, counted from when each one was due: one refresh as a rule, two when a frame came too
/// late for its own. Anything in between would show as a judder.
struct FrameClock {
    /// How long one refresh lasts, learnt from the frames themselves.
    private var period: Double = 1.0 / 60
    private var last: Double?
    /// When the last frame was due, had there been no wobble.
    private var due: Double = 0
    private var recent: [Double] = []

    /// The step for a frame asked for at `time` (seconds).
    mutating func step(at time: Double) -> Double {
        guard let was = last else { last = time; due = time; return period }
        last = time
        let gap = time - was
        if gap > 0.25 || gap < 0 { due = time; recent.removeAll(); return max(gap, 0) }   // a stall: carry on from here
        learn(gap, at: time)
        let n = max(1, ((time - due) / period).rounded())
        due += n * period
        due += (time - due) * 0.1                                    // follow the refreshes, not the wobble
        return n * period
    }

    private mutating func learn(_ gap: Double, at time: Double) {
        recent.append(gap)
        if recent.count > 15 { recent.removeFirst() }
        if abs(gap - period) < period * 0.4 { period += (gap - period) * 0.01 }
        // A faster screen, or one that has sped up: three frames running much closer together than a
        // refresh is thought to last. (Slower frames are simply two refreshes each, or three.)
        if recent.count >= 3, recent.suffix(3).allSatisfy({ $0 < period * 0.7 }) {
            period = recent.suffix(3).reduce(0, +) / 3
            due = time - gap
        }
        // A screen a little faster or slower than thought (50 or 75 a second, say): the time the last frames
        // took over the refreshes they took, which the wobble of single frames hardly moves.
        guard recent.count == 15 else { return }
        let each = recent.reduce(0, +) / recent.reduce(0) { $0 + max(1, ($1 / period).rounded()) }
        if abs(each - period) > period * 0.06 { period = each; due = time - each }
    }
}

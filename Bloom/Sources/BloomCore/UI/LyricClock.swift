import Foundation

/// The lyrics run on two clocks. The light on the words follows `song`, and waits where it is when the
/// song is paused. The lines coming and going follow `stage`: the same time while the song plays, but
/// after a pause it runs on until every fade that had begun is finished, so a pause never leaves lines
/// hanging half gone on top of each other. Playing again, `stage` waits for the song to catch up, so
/// nothing that has finished jumps back.
struct LyricClock: Equatable {
    var song: Double
    var stage: Double
    /// Only lines that had begun to go by this moment of the song go by `stage`; the others wait for it.
    var begun = -Double.infinity
    /// The last line that may come in by `stage`.
    var last = -1

    /// Playing: one time for everything.
    init(_ t: Double) { song = t; stage = t }

    init(song: Double, stage: Double, begun: Double, last: Int) {
        self.song = song; self.stage = max(stage, song); self.begun = begun; self.last = last
    }

    /// How far the comings and goings are ahead of the song.
    var early: Double { stage - song }
}

/// A pause, and what the lines still do in it.
struct LyricPause: Equatable {
    /// The moment of the song it was paused at.
    let moment: Double
    private(set) var begun: Double
    private(set) var last: Int
    /// The stage's time was `from` at `at` (a wall clock time), and runs on from there to `to`.
    private(set) var from: Double
    private(set) var at: Double
    private(set) var to: Double

    init(at moment: Double, from stage: Double, wall time: Double, lines: [LyricLine], duration: Double) {
        let rest = LyricStage.rest(from: moment, in: lines, gaps: Interlude.gaps(in: lines, duration: duration))
        self.moment = moment; begun = rest.begun; last = rest.last
        from = stage; at = time; to = max(rest.at, stage)
    }

    /// The clock at wall time `time`, the song being at `song`.
    func clock(song: Double, at time: Double) -> LyricClock {
        LyricClock(song: song, stage: min(from + max(time - at, 0), to), begun: begun, last: last)
    }

    /// The song plays again: the stage stays where it is until the song gets there.
    mutating func hold(at stage: Double) { from = stage; to = stage }
}

import Foundation
import AppKit
import SwiftUI

/// Everything the screen shows. The app fills it from Music.app; the screen saver from the state files.
/// Use it from the main thread; the 3D scene takes its own copies of what it needs.
public final class NowPlayingModel: ObservableObject {
    @Published public private(set) var title = ""
    @Published public private(set) var artist = ""
    @Published public private(set) var album = ""
    @Published public private(set) var palette: [RGB] = Palette.fallback(seed: 42)
    /// The lyrics as fetched and timed: what is saved, and what the beat is lined up from.
    @Published public private(set) var lyrics: [LyricLine] = []
    /// The same lines ready to show: a second voice split out to sing under its line, words sized by
    /// how loud they are sung (`Voices.prepare`).
    @Published public private(set) var shownLyrics: [LyricLine] = []
    @Published public private(set) var synced = false
    @Published public private(set) var lyricsLoading = false
    @Published public private(set) var isPlaying = false
    @Published public var artwork: NSImage?
    @Published public var statusHint: String?
    /// In full screen over the whole display: how much of the top the camera housing takes (points),
    /// so the lyrics, logo and buttons sit below it while the scene fills the strip beside it.
    @Published public var topInset: CGFloat = 0
    /// Esc when there is nothing to back out of in the scene (the app: leave full screen).
    public var onEscape: (() -> Void)?
    /// The app's launch: "Vesper" on frosted glass, before the flower forms.
    @Published public private(set) var splash = false

    public let scene = BloomScene()
    /// Flying with a dragon: the lyrics circle the flower and the title moves to the top.
    @Published public private(set) var riding = false
    /// Zoomed in, or riding: the button that brings the normal view back is showing.
    @Published public private(set) var zoomed = false
    public private(set) var songID = ""
    /// When the song's beats fall (from its tempo and its synced lyrics); nil until worked out.
    public private(set) var rhythm: Rhythm?

    private var basePosition: Double = 0
    private var baseTime: Double = Date().timeIntervalSince1970
    private var genome = FlowerGenome.from(title: "Vesper")

    public init() {
        scene.onZoomChange = { [weak self] z in
            guard let self, self.zoomed != z else { return }
            withAnimation(.easeInOut(duration: 0.35)) { self.zoomed = z }
        }
        scene.onRideChange = { [weak self] r in
            guard let self, self.riding != r else { return }
            withAnimation(.easeInOut(duration: 0.9)) { self.riding = r }
        }
        // Give Music a moment to say what is playing, so the launch animation builds that song's
        // flower; only if nothing is playing grow the app's own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.songID.isEmpty else { return }
            self.scene.showAsync(genome: self.genome, palette: self.palette, regrow: true)
        }
    }

    /// Show "Vesper" on glass for a moment, holding the flower back; then the glass melts away and
    /// the flower rises from its particles, and the dragons fly in. Call it once, at launch.
    public func playSplash(for seconds: Double = 2.6) {
        splash = true
        scene.holdIntro()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.scene.beginIntro()
            withAnimation(.easeInOut(duration: 1.3)) { self.splash = false }
        }
    }

    // MARK: Song + position

    /// How long the song is (seconds; 0 if not known). The petals finish falling as it ends.
    public private(set) var duration: Double = 0

    public func setSong(id: String, title: String, artist: String, album: String, palette: [RGB], duration: Double = 0) {
        guard id != songID else { return }
        songID = id
        self.duration = duration
        rhythm = nil
        scene.setRhythm(nil)
        scene.setSongClock(position: 0, playing: isPlaying, duration: duration)
        withAnimation(.easeInOut(duration: 0.6)) {
            self.title = title; self.artist = artist; self.album = album
        }
        lyrics = []; shownLyrics = []; synced = false; pause = nil
        self.palette = palette
        genome = FlowerGenome.from(title: title).avoiding(genome.kind)
        scene.showAsync(genome: genome, palette: palette, regrow: true)
    }

    /// Recolour without regrowing (artwork usually arrives a moment after the title).
    public func setPalette(_ p: [RGB]) {
        guard p != palette, !p.isEmpty else { return }
        palette = p
        scene.showAsync(genome: genome, palette: p, regrow: false)
    }

    public func setLyrics(_ lines: [LyricLine], synced: Bool) {
        lyrics = LRC.timed(lines); shownLyrics = Voices.prepare(lyrics); self.synced = synced; lyricsLoading = false
        let now = Date().timeIntervalSince1970, t = position(at: now) + LyricStage.ahead
        pause = isPlaying ? nil : LyricPause(at: t, from: t, wall: now, lines: shownLyrics, duration: duration)
    }

    public func setLyricsLoading() { lyricsLoading = true }

    /// The song's beats. The flower, the dragons and the background pulse on them.
    public func setRhythm(_ r: Rhythm?) {
        guard r != rhythm else { return }
        rhythm = r
        scene.setRhythm(r)
    }

    public func setPosition(_ position: Double, playing: Bool, at time: Double = Date().timeIntervalSince1970) {
        // Follow the player closely (the beats depend on it) but smoothly: a real jump (seeking,
        // pausing) is taken at once; the small wobble of each reading is eased in, so the lyrics
        // never stutter.
        let predicted = self.position(at: time)
        let error = position - predicted
        let clock = lyricClock(at: time)
        if !playing || !isPlaying || abs(error) > 0.35 {
            basePosition = position; baseTime = time
        } else {
            basePosition = predicted + error * 0.3; baseTime = time
        }
        if isPlaying != playing { isPlaying = playing }
        settleLyrics(from: clock, at: time)
        if !songID.isEmpty {
            scene.setSongClock(position: self.position(at: Date().timeIntervalSince1970), playing: playing, duration: duration)
        }
    }

    public func position(at time: Double = Date().timeIntervalSince1970) -> Double {
        isPlaying ? basePosition + (time - baseTime) : basePosition
    }

    // MARK: The lyrics' clock

    private var pause: LyricPause?

    /// The time for the lyrics: they run a touch ahead of the song, and finish their fades in a pause.
    func lyricClock(at time: Double = Date().timeIntervalSince1970) -> LyricClock {
        let t = position(at: time) + LyricStage.ahead
        return pause?.clock(song: t, at: time) ?? LyricClock(t)
    }

    /// After each reading of the player: `was` is the lyrics' clock just before it.
    private func settleLyrics(from was: LyricClock, at time: Double) {
        let t = position(at: time) + LyricStage.ahead
        // A pause is often noticed a moment late, and the reading steps back a little: that's still the
        // same place in the song. Further away is another one, where nothing has begun yet.
        let jumped = abs(t - was.song) > 1.5
        if isPlaying {
            if jumped || t >= was.stage { pause = nil } else { pause?.hold(at: was.stage) }
        } else {
            let moment = jumped ? t : max(t, was.song, pause?.moment ?? t)
            if !jumped, let p = pause, moment <= p.moment { return }        // the same pause, read again
            pause = LyricPause(at: moment, from: jumped ? t : was.stage, wall: time, lines: shownLyrics, duration: duration)
        }
    }

    // MARK: Playback controls (always at the top centre; bottom right while riding a dragon)

    public enum Command { case playPause, next, previous, shuffle, cycleRepeat }
    /// Music's repeat setting: off, the whole list, or this one song.
    public enum RepeatMode: String { case off, all, one }
    /// Sends a command to Music. The app sets it; the screen saver leaves it nil and shows no controls.
    public var onCommand: ((Command) -> Void)?
    @Published public var shuffle = false
    @Published public var repeatMode: RepeatMode = .off

    public func send(_ c: Command) {
        onCommand?(c)
        switch c {                         // show it at once; Music confirms on the next poll
        case .playPause: setPosition(position(), playing: !isPlaying)
        case .shuffle: shuffle.toggle()
        case .cycleRepeat: repeatMode = repeatMode == .off ? .all : (repeatMode == .all ? .one : .off)
        case .next, .previous: break
        }
    }
}

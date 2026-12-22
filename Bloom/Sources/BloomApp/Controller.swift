import Foundation
import AppKit
import BloomCore

/// Glue: polls Music, fetches lyrics, artwork and the song's tempo, works out its beats, and shares
/// everything with the screen saver through small files. Nothing listens to the Mac's sound: the
/// tempo is measured from Apple's free preview clip of the song and lined up by the synced lyrics.
///
/// Anything slow (AppleScript round trips to Music, decoding artwork, picking colours, file writes)
/// runs on background queues, so the animation never waits for it. The model is only touched on main.
final class Controller {
    let model = NowPlayingModel()
    private let bridge = MusicBridge()
    private let store = StateStore.shared
    private let musicQueue = DispatchQueue(label: "inkbloom.music", qos: .userInitiated)
    private let workQueue = DispatchQueue(label: "inkbloom.work", qos: .utility)
    private var pollTimer: Timer?
    private var liveTimer: Timer?
    private var current: TrackInfo?
    private var loadToken = 0
    private var lyricLookup: Task<Void, Never>?
    private var songState: SongState?
    private var polling = false

    func start() {
        model.onCommand = { [weak self] c in self?.command(c) }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
        liveTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.writeLive() }
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] _ in
            self?.poll()
        }
        poll()
    }

    private var hintUntil: Date = .distantPast
    private func flash(_ text: String, seconds: Double) {
        model.statusHint = text
        hintUntil = Date().addingTimeInterval(seconds)
    }

    private func poll() {
        guard !polling else { return }          // one AppleScript round trip at a time
        polling = true
        pollStarted = Date()
        musicQueue.async { [weak self] in
            guard let self else { return }
            let before = Date().timeIntervalSince1970
            let status = self.bridge.read()
            let asked = (before + Date().timeIntervalSince1970) / 2      // when Music read its position
            DispatchQueue.main.async {
                self.polling = false
                self.apply(status, at: asked)
            }
        }
    }

    private func setHint(_ text: String?) {
        if Date() > hintUntil, model.statusHint != text { model.statusHint = text }
    }

    private func apply(_ status: MusicStatus, at time: Double) {
        switch status {
        case .notRunning:
            model.setPosition(model.position(), playing: false)
            setHint("Open Music and play a song")
        case .stopped:
            model.setPosition(0, playing: false)
            setHint("Press play in Music")
        case .denied:
            model.setPosition(model.position(), playing: false)
            model.statusHint = "Allow Vesper to control Music in System Settings › Privacy & Security › Automation"
        case .error(let message):
            errorsInARow += 1
            if errorsInARow >= 3 { model.setPosition(model.position(), playing: false) }   // not a blip
            // Never fail silently: show it, and keep a note for troubleshooting.
            setHint("Couldn't read Music: \(message)")
            let dir = store.directory
            workQueue.async {
                let log = dir.appendingPathComponent("music-errors.log")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let line = Data("\(Date()) \(message)\n".utf8)
                if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line); try? h.close() }
                else { try? line.write(to: log) }
            }
        case .track(let t):
            setHint(nil)
            errorsInARow = 0
            if t.id != current?.id { songChanged(t) }
            current = t
            // Just after play/pause, a reading already on its way still has the old state: keep the new one.
            let playing = Date() < playSettles ? model.isPlaying : t.state == "playing"
            model.setPosition(t.position, playing: playing, at: time)
            if Date() > commandSettles {
                if model.shuffle != t.shuffle { model.shuffle = t.shuffle }
                let rep = NowPlayingModel.RepeatMode(rawValue: t.repeatMode) ?? .off
                if model.repeatMode != rep { model.repeatMode = rep }
            }
        }
    }

    private func songChanged(_ t: TrackInfo) {
        loadToken += 1
        let token = loadToken
        let fallback = Palette.fallback(seed: UInt64(truncatingIfNeeded: t.album.hashValue))
        model.artwork = nil
        model.setSong(id: t.id, title: t.title, artist: t.artist, album: t.album, palette: fallback, duration: t.duration)
        model.setLyricsLoading()
        songState = SongState(id: t.id, title: t.title, artist: t.artist, album: t.album,
                              duration: t.duration, palette: fallback, lyrics: [], synced: false)
        saveSong()

        // The beat: the tempo from the song's preview clip, lined up by its synced lyrics. Each
        // arrives in its own time; the rhythm is worked out again as each does, and an even beat
        // stands in if neither has come after a few seconds.
        tempo = nil; tempoTried = false; lyricSource = nil
        loadLyrics(t, token: token)                   // first: the opening lines must not be missed
        workQueue.async { [store] in try? FileManager.default.removeItem(at: store.artworkURL) }   // no stale cover
        Task { @MainActor in
            let est = await OnlineLookup.tempo(title: t.title, artist: t.artist, duration: t.duration)
            guard token == self.loadToken else { return }
            self.tempo = est
            self.tempoTried = true
            self.updateRhythm(t, token: token)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, token == self.loadToken, self.model.rhythm == nil else { return }
            self.updateRhythm(t, token: token)
        }

        // The artwork, read off the main thread (from Music, else Apple's catalogue).
        musicQueue.async { [weak self] in
            guard let self else { return }
            let art = self.bridge.artworkData()
            if let art { self.processArtwork(art, token: token) }
            DispatchQueue.main.async {
                guard token == self.loadToken, art == nil else { return }
                Task { @MainActor in
                    if let img = await OnlineLookup.artwork(artist: t.artist, album: t.album, title: t.title),
                       let data = img.tiffRepresentation, token == self.loadToken {
                        self.workQueue.async { self.processArtwork(data, token: token) }
                    }
                }
            }
        }
    }

    /// Online lyrics as they come (a first answer, then perhaps better timing); if none are found,
    /// Music's own lyrics for the song, if it has any.
    private func loadLyrics(_ t: TrackInfo, token: Int) {
        lyricLookup?.cancel()                         // the song before may have been skipped
        lyricLookup = Task { @MainActor in
            await OnlineLookup.lyrics(title: t.title, artist: t.artist, album: t.album, duration: t.duration) {
                [weak self] lines, synced, final in
                guard let self, token == self.loadToken else { return }
                if !lines.isEmpty {
                    if lines != self.lyricSource?.lines { self.useLyrics(lines, synced: synced, t, token: token) }
                } else if final, self.lyricSource == nil {
                    self.musicQueue.async { [weak self] in
                        guard let self else { return }
                        let local = self.bridge.localLyrics()
                        DispatchQueue.main.async {
                            guard token == self.loadToken, self.lyricSource == nil else { return }
                            var (lines, synced): ([LyricLine], Bool) = ([], false)
                            if let local, !LyricPick.isInstrumental(title: t.title) {
                                let parsed = LRC.parse(local)
                                (lines, synced) = parsed.isEmpty ? (LRC.plain(local, duration: t.duration), false) : (parsed, true)
                            }
                            self.useLyrics(lines, synced: synced, t, token: token)
                        }
                    }
                }
            }
        }
    }

    private func useLyrics(_ lines: [LyricLine], synced: Bool, _ t: TrackInfo, token: Int) {
        model.setLyrics(lines, synced: synced)
        songState?.lyrics = model.lyrics
        songState?.synced = synced
        saveSong()
        lyricSource = (lines, synced)
        updateRhythm(t, token: token)
    }

    // MARK: Rhythm

    private var tempo: Tempo.Estimate?
    private var tempoTried = false
    /// The lyrics as the service gave them (their word timings are real, not estimated).
    private var lyricSource: (lines: [LyricLine], synced: Bool)?

    private func updateRhythm(_ t: TrackInfo, token: Int) {
        let tempo = self.tempo, tried = tempoTried, source = lyricSource
        let bpmTag = current?.id == t.id ? current?.bpm ?? 0 : 0
        let title = t.title, dir = store.directory
        workQueue.async { [weak self] in
            let r = Rhythm.make(tempo: tempo, fallbackBPM: bpmTag, lines: source?.lines ?? [],
                                synced: source?.synced ?? false, duration: t.duration)
            // A note of what was found, for troubleshooting.
            let from = tempo.map { String(format: "preview clip (sure %.2f, punch %.2f)", $0.confidence, $0.punch) }
                ?? (bpmTag > 0 ? "the song's tempo tag" : (tried ? "no clip found" : "no clip yet"))
            let line = String(format: "%@ — %.1f BPM from %@; lined up by %d lyric lines%@; beats sure %.2f\n",
                              title, r.bpm, from, source?.lines.count ?? 0,
                              source?.lines.contains { !$0.words.isEmpty } == true ? " (word timing)" : "",
                              r.sure)
            try? line.write(to: dir.appendingPathComponent("rhythm.txt"), atomically: true, encoding: .utf8)
            DispatchQueue.main.async {
                guard let self, token == self.loadToken else { return }
                self.model.setRhythm(r)
                self.songState?.rhythm = r
                self.saveSong()
            }
        }
    }

    /// Decode, downsize and pick colours from the artwork in the background, then hand the results to main.
    private func processArtwork(_ data: Data, token: Int) {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 600,
                kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return }
        let pal = Palette.extract(from: thumb)
        let png = NSBitmapImageRep(cgImage: thumb).representation(using: .png, properties: [:])
        let img = NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
        DispatchQueue.main.async { [weak self] in
            guard let self, token == self.loadToken else { return }      // a song skipped past: drop it
            if let png { self.workQueue.async { [store = self.store] in try? store.writeArtwork(png) } }
            self.model.artwork = img
            self.model.setPalette(pal)
            self.songState?.palette = pal
            self.saveSong()
        }
    }

    private func saveSong() {
        guard let s = songState else { return }
        workQueue.async { [store] in try? store.write(s) }
    }

    private func writeLive() {
        // Music has stopped answering (a question to it has hung): stop the clock, let the Mac sleep.
        if model.isPlaying, polling, Date().timeIntervalSince(pollStarted) > 5 {
            model.setPosition(model.position(), playing: false)
        }
        guard let s = songState else { return }
        let live = LiveState(songID: s.id, position: model.position(), at: Date().timeIntervalSince1970,
                             isPlaying: model.isPlaying)
        workQueue.async { [store] in try? store.write(live) }
    }

    /// A playback button (or its menu item): tell Music, then read it back straight away.
    private var commandSettles = Date.distantPast, playSettles = Date.distantPast
    /// When the question to Music now on its way was asked, and how many in a row have failed.
    private var pollStarted = Date(), errorsInARow = 0
    private func command(_ c: NowPlayingModel.Command) {
        commandSettles = Date().addingTimeInterval(1.2)    // don't let a poll already on its way undo the button
        if c == .playPause { playSettles = commandSettles }
        musicQueue.async { [weak self] in
            guard let self else { return }
            let err = self.bridge.send(c)
            DispatchQueue.main.async {
                if let err, c == .shuffle { self.flash("Music wouldn't change shuffle here: \(err)", seconds: 5) }
                if let err, c == .cycleRepeat { self.flash("Music wouldn't change repeat here: \(err)", seconds: 5) }
                self.poll()
            }
        }
    }

    /// Menu: look through the next dragon's eyes (each press moves to the next one).
    private var nextRider = 0
    func rideNextDragon() {
        model.scene.ride(dragon: nextRider % 3)
        nextRider += 1
    }

    /// Menu: the same as the buttons at the top.
    func send(_ c: NowPlayingModel.Command) { model.send(c) }

    /// Menu: see the last second's burst, or the ending's fire, without waiting for the song to get there.
    func previewDrop() { model.scene.drop() }
    func previewEnding() { model.scene.playFinale() }
}

import ScreenSaver
import SwiftUI
import AppKit
import BloomCore

/// The screen saver version (optional). It reads what the Vesper app writes to
/// ~/Library/Application Support/Inkbloom and shows the same flower, dragons, lyrics and beat.
@objc(VesperSaverView)
public final class BloomSaverView: ScreenSaverView {
    private let model = NowPlayingModel()
    private let store = StateStore.shared
    private var host: NSHostingView<RootView>?
    private var timer: Timer?
    private var songID = ""
    private var lyrics: [LyricLine]?
    private var songDate: Date?
    private var palette: [RGB] = []
    private var artworkDate: Date?
    private var quitting: DispatchWorkItem?

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1 / 30
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        let h = NSHostingView(rootView: RootView(model: model, compact: isPreview))
        h.frame = bounds
        h.autoresizingMask = [.width, .height]
        addSubview(h)
        host = h
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(willStop), name: Notification.Name("com.apple.screensaver.willstop"), object: nil)
        readState()
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    public override func startAnimation() {
        super.startAnimation()
        quitting?.cancel(); quitting = nil
        if let h = host, h.superview == nil {             // back from a stop: draw again
            h.frame = bounds
            addSubview(h)
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.readState() }
    }

    public override func stopAnimation() {
        super.stopAnimation()
        timer?.invalidate(); timer = nil
    }

    /// The screen saver is ending. Since macOS 14 its host process keeps the view alive (and drawing)
    /// after it closes, and makes a new one next time; so stop drawing now (take the scene out of the
    /// window) and, when this is the real screen saver rather than the preview in Settings, let the
    /// host process end a moment later — macOS starts it afresh the next time.
    @objc private func willStop() {
        stopAnimation()
        host?.removeFromSuperview()
        guard !isPreview else { return }
        let quit = DispatchWorkItem { exit(0) }
        quitting = quit
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: quit)
    }

    public override func animateOneFrame() {}   // SwiftUI + SceneKit draw themselves

    private func readState() {
        // The song's file changes a few times per song: read it only then.
        let songStamp = (try? store.songURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if songStamp != songDate || songStamp == nil, let s = store.readSong() {
            songDate = songStamp
            if s.id != songID {
                songID = s.id; lyrics = nil; palette = []; artworkDate = nil
                model.setSong(id: s.id, title: s.title, artist: s.artist, album: s.album, palette: s.palette, duration: s.duration)
            }
            if s.lyrics != lyrics {
                lyrics = s.lyrics
                model.setLyrics(s.lyrics, synced: s.synced)
            }
            if s.palette != palette { palette = s.palette; model.setPalette(s.palette) }
            model.setRhythm(s.rhythm)
            let date = (try? store.artworkURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if date != artworkDate {
                artworkDate = date
                model.artwork = NSImage(contentsOf: store.artworkURL)
            }
        }
        guard let live = store.readLive(), live.songID == songID else { return }
        let now = Date().timeIntervalSince1970
        let fresh = now - live.at < 20                      // the app is still running
        model.setPosition(live.position(now: now), playing: live.isPlaying && fresh)
    }

    public override var hasConfigureSheet: Bool { false }
    public override var configureSheet: NSWindow? { nil }
}

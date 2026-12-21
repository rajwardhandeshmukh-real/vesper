import Testing
import Foundation
import CoreGraphics
@testable import BloomCore

@Suite struct StateTests {
    @Test func songAndLiveStateRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = StateStore(directory: dir)
        let song = SongState(id: "abc", title: "Yellow", artist: "Coldplay", album: "Parachutes",
                             duration: 266, palette: [RGB(1, 0.8, 0)],
                             lyrics: [LyricLine(time: 1, text: "Look at the stars")], synced: true,
                             rhythm: .steady(bpm: 87, duration: 266))
        try store.write(song)
        let live = LiveState(songID: "abc", position: 12, at: 1000, isPlaying: true)
        try store.write(live)
        #expect(store.readSong() == song)
        #expect(store.readLive() == live)
    }

    /// A song file from before the rhythm existed still loads.
    @Test func olderSongFilesStillLoad() throws {
        let json = #"{"id":"a","title":"T","artist":"A","album":"B","duration":100,"palette":[],"lyrics":[],"synced":false}"#
        let s = try JSONDecoder().decode(SongState.self, from: Data(json.utf8))
        #expect(s.rhythm == nil && s.title == "T")
        let live = #"{"songID":"a","position":3,"at":5,"isPlaying":true,"level":0.2,"beats":4,"drops":0,"lastBeatStrength":0.5}"#
        #expect(try JSONDecoder().decode(LiveState.self, from: Data(live.utf8)).position == 3)
    }

    @Test func livePositionMovesWithTime() {
        let live = LiveState(songID: "x", position: 10, at: 100, isPlaying: true)
        #expect(abs(live.position(now: 102.5) - 12.5) < 1e-9)
        let paused = LiveState(songID: "x", position: 10, at: 100, isPlaying: false)
        #expect(paused.position(now: 200) == 10)
    }

    @Test func solidRedImageGivesRed() {
        let ctx = CGContext(data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 80,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        let pal = Palette.extract(from: ctx.makeImage()!)
        #expect(pal.first!.r > 0.9 && pal.first!.g < 0.1)
    }
}

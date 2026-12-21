import Foundation

/// What the app tells the screen saver about the current song (written when the song changes).
public struct SongState: Codable, Equatable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var palette: [RGB]
    public var lyrics: [LyricLine]
    public var synced: Bool
    /// When the beats fall, so the screen saver pulses exactly as the app does.
    public var rhythm: Rhythm?
    public init(id: String, title: String, artist: String, album: String, duration: Double,
                palette: [RGB], lyrics: [LyricLine], synced: Bool, rhythm: Rhythm? = nil) {
        self.id = id; self.title = title; self.artist = artist; self.album = album
        self.duration = duration; self.palette = palette; self.lyrics = lyrics; self.synced = synced
        self.rhythm = rhythm
    }
}

/// Where the song is, written ten times a second.
public struct LiveState: Codable, Equatable {
    public var songID: String
    public var position: Double
    public var at: Double            // seconds since 1970 when `position` was read
    public var isPlaying: Bool
    public init(songID: String, position: Double, at: Double, isPlaying: Bool) {
        self.songID = songID; self.position = position; self.at = at; self.isPlaying = isPlaying
    }
    public func position(now: Double) -> Double { isPlaying ? position + (now - at) : position }
}

public struct StateStore {
    public let directory: URL
    public init(directory: URL) { self.directory = directory }

    /// The user's real home, even inside the screen saver's sandbox.
    public static var shared: StateStore {
        let home: String
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { home = String(cString: dir) }
        else { home = NSHomeDirectory() }
        return StateStore(directory: URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/Inkbloom", isDirectory: true))
    }

    public var songURL: URL { directory.appendingPathComponent("song.json") }
    var liveURL: URL { directory.appendingPathComponent("live.json") }
    public var artworkURL: URL { directory.appendingPathComponent("artwork.png") }

    public func writeArtwork(_ png: Data) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try png.write(to: artworkURL, options: .atomic)
    }

    private func save<T: Encodable>(_ v: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(v).write(to: url, options: .atomic)
    }
    public func write(_ s: SongState) throws { try save(s, to: songURL) }
    public func write(_ l: LiveState) throws { try save(l, to: liveURL) }
    public func readSong() -> SongState? {
        (try? Data(contentsOf: songURL)).flatMap { try? JSONDecoder().decode(SongState.self, from: $0) }
    }
    public func readLive() -> LiveState? {
        (try? Data(contentsOf: liveURL)).flatMap { try? JSONDecoder().decode(LiveState.self, from: $0) }
    }
}

import Foundation
import AppKit
import BloomCore

/// Reads the Music app with AppleScript: no Apple developer account or MusicKit needed.
struct TrackInfo: Equatable {
    var state: String        // "playing", "paused"
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var id: String
    var shuffle = false
    var repeatMode = "off"   // "off", "all", "one"
    var bpm: Double = 0      // the file's own tempo tag, when it has one
}

typealias PlaybackCommand = NowPlayingModel.Command

enum MusicStatus: Equatable {
    case notRunning, stopped, denied, error(String)
    case track(TrackInfo)
}

final class MusicBridge {
    private let sep = "\u{1F}"
    private lazy var poll = NSAppleScript(source: """
    if application "Music" is running then
      tell application "Music"
        set theState to player state as string
        if theState is "stopped" then return "STOPPED"
        try
          set theTrack to current track
        on error
          return "STOPPED"
        end try
        set theSep to ASCII character 31
        set theName to ""
        set theArtist to ""
        set theAlbum to ""
        set theDuration to 0
        set theID to ""
        try
          set theName to name of theTrack
        end try
        try
          set theArtist to artist of theTrack
        end try
        try
          set theAlbum to album of theTrack
        end try
        try
          set theDuration to duration of theTrack
        end try
        try
          set theID to persistent ID of theTrack
        end try
        set thePosition to 0
        try
          set thePosition to player position
        end try
        set theShuffle to "0"
        try
          if shuffle enabled then set theShuffle to "1"
        end try
        set theRepeat to "off"
        try
          set theRepeat to song repeat as string
        end try
        set theBPM to 0
        try
          set theBPM to bpm of theTrack
        end try
        return theState & theSep & theName & theSep & theArtist & theSep & theAlbum & theSep & (theDuration as string) & theSep & (thePosition as string) & theSep & theID & theSep & theShuffle & theSep & theRepeat & theSep & (theBPM as string)
      end tell
    else
      return "NOTRUNNING"
    end if
    """)!

    private lazy var artScript = NSAppleScript(source: """
    tell application "Music" to get raw data of artwork 1 of current track
    """)!

    private lazy var lyricsScript = NSAppleScript(source: """
    tell application "Music" to get lyrics of current track
    """)!

    private static func number(_ s: String) -> Double {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    func read() -> MusicStatus {
        var err: NSDictionary?
        let result = poll.executeAndReturnError(&err)
        if let err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -1743 { return .denied }                  // Automation permission refused
            return .error(err[NSAppleScript.errorMessage] as? String ?? "AppleScript error \(code)")
        }
        guard let s = result.stringValue else { return .error("No reply from Music") }
        if s == "NOTRUNNING" { return .notRunning }
        if s == "STOPPED" { return .stopped }
        let p = s.components(separatedBy: sep)
        guard p.count >= 7 else { return .error("Unexpected reply") }
        let id = p[6].isEmpty ? "\(p[1])|\(p[2])|\(p[3])" : p[6]
        return .track(TrackInfo(state: p[0], title: p[1], artist: p[2], album: p[3],
                                duration: Self.number(p[4]), position: Self.number(p[5]), id: id,
                                shuffle: p.count > 7 && p[7] == "1",
                                repeatMode: p.count > 8 && ["all", "one"].contains(p[8]) ? p[8] : "off",
                                bpm: p.count > 9 ? Self.number(p[9]) : 0))
    }

    /// Play/pause, skip and shuffle, as if pressed in Music. Returns an error message, if any.
    @discardableResult
    func send(_ command: PlaybackCommand) -> String? {
        let line: String
        switch command {
        case .playPause: line = "playpause"
        case .next: line = "next track"
        case .previous: line = "back track"            // like Music's own back button
        case .shuffle: line = "set shuffle enabled to not shuffle enabled"
        case .cycleRepeat:      // off → all → one → off, as Music's own button does
            line = "if song repeat is off then\nset song repeat to all\nelse if song repeat is all then\nset song repeat to one\nelse\nset song repeat to off\nend if"
        }
        var err: NSDictionary?
        NSAppleScript(source: "tell application \"Music\"\n\(line)\nend tell")?.executeAndReturnError(&err)
        return err.map { $0[NSAppleScript.errorMessage] as? String ?? "AppleScript error" }
    }

    /// Embedded artwork (works for most library and many streamed songs).
    func artworkData() -> Data? {
        var err: NSDictionary?
        let r = artScript.executeAndReturnError(&err)
        guard err == nil else { return nil }
        let d = r.data
        return d.count > 100 ? d : nil
    }

    /// Lyrics saved inside a local file, if any.
    func localLyrics() -> String? {
        var err: NSDictionary?
        let r = lyricsScript.executeAndReturnError(&err)
        guard err == nil, let s = r.stringValue, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }
}

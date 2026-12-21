import Foundation
import AppKit
import AVFoundation
import BloomCore

/// Lyrics from LRCLIB (free, no key); artwork, and the song's preview clip for its tempo, from the
/// public iTunes Search API.
enum OnlineLookup {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        // Who is asking, as LRCLIB asks apps to say: name, version and home page.
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        c.httpAdditionalHeaders = ["User-Agent": "Vesper/\(version) (https://github.com/rajwardhandeshmukh-real/vesper)"]
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()

    private static func url(_ base: String, _ items: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    private struct LRCLibItem: Decodable {
        let lyricsfile: String?          // word-by-word timing, when LRCLIB has it
        let syncedLyrics: String?
        let plainLyrics: String?
        let instrumental: Bool?
        let duration: Double?
    }

    /// Looks up the song's lyrics and hands them over as they come. LRCLIB's exact match is not always
    /// well timed, so every upload of the song is fetched too, and the timing the careful ones agree on
    /// wins (see LyricPick). `found(lines, synced, final)` is called once or twice: with the exact match
    /// as soon as it arrives (when it is timed), then, final, with the best of all of them. Final with no
    /// lines: nothing was found (or the song has no singing).
    static func lyrics(title: String, artist: String, album: String, duration: Double,
                       found: @escaping @MainActor (_ lines: [LyricLine], _ synced: Bool, _ final: Bool) -> Void) async {
        if LyricPick.isInstrumental(title: title) { await found([], false, true); return }
        var q = ["track_name": title, "artist_name": artist]
        if !album.isEmpty { q["album_name"] = album }
        if duration > 0 { q["duration"] = String(Int(duration.rounded())) }
        let exactRequest = URLRequest(url: url("https://lrclib.net/api/get", q), timeoutInterval: 10)
        let searchRequest = URLRequest(url: url("https://lrclib.net/api/search",
                                                ["track_name": FlowerGenome.cleanTitle(title), "artist_name": artist]),
                                       timeoutInterval: 8)
        async let exactReply = try? session.data(for: exactRequest)
        async let searchReply = try? session.data(for: searchRequest)

        func timed(_ item: LRCLibItem) -> LyricPick.Candidate? {
            if let y = item.lyricsfile, !y.isEmpty {
                let lines = LyricsFile.parse(y)
                if lines.count > 2, lines.contains(where: { !$0.words.isEmpty }) {
                    return LyricPick.Candidate(lines: lines, duration: item.duration)
                }
            }
            if let s = item.syncedLyrics, !s.isEmpty {
                let lines = LRC.parse(s)
                if !lines.isEmpty { return LyricPick.Candidate(lines: lines, duration: item.duration) }
            }
            return nil
        }

        var items: [LRCLibItem] = []
        if let (data, resp) = await exactReply, (resp as? HTTPURLResponse)?.statusCode == 200,
           let item = try? JSONDecoder().decode(LRCLibItem.self, from: data) {
            if item.instrumental == true { await found([], false, true); return }
            items.append(item)
            // Show it now; the search may still find better timing.
            if let c = timed(item), let ok = LyricPick.best([c], duration: duration) { await found(ok.lines, true, false) }
        }
        if let (data, _) = await searchReply, let more = try? JSONDecoder().decode([LRCLibItem].self, from: data) {
            // Closest in length first (the order matters only when nothing else decides).
            items += more.enumerated().sorted {
                let a = abs(($0.element.duration ?? 0) - duration), b = abs(($1.element.duration ?? 0) - duration)
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element)
        }
        let candidates = items.compactMap(timed)
        let pick = await Task.detached(priority: .userInitiated) { LyricPick.best(candidates, duration: duration) }.value
        if let pick { await found(pick.lines, true, true); return }
        // Nothing timed: the words alone, spread over the song.
        if let p = items.lazy.compactMap(\.plainLyrics).first(where: { !$0.isEmpty }) {
            await found(LRC.plain(p, duration: duration), false, true); return
        }
        await found([], false, true)
    }

    private struct ITunesResults: Decodable {
        struct R: Decodable { let artworkUrl100: String? }
        let results: [R]
    }

    static func artwork(artist: String, album: String, title: String) async -> NSImage? {
        let term = album.isEmpty ? "\(artist) \(title)" : "\(artist) \(album)"
        let u = url("https://itunes.apple.com/search", ["term": term, "entity": album.isEmpty ? "song" : "album", "limit": "1"])
        guard let (data, _) = try? await session.data(from: u),
              let r = try? JSONDecoder().decode(ITunesResults.self, from: data),
              let small = r.results.first?.artworkUrl100,
              let big = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")),
              let (img, _) = try? await session.data(from: big) else { return nil }
        return NSImage(data: img)
    }

    // MARK: Tempo, from the song's 30-second preview

    private struct SongResults: Decodable {
        struct R: Decodable {
            let trackName: String?
            let artistName: String?
            let trackTimeMillis: Double?
            let previewUrl: String?
        }
        let results: [R]
    }

    private static func plain(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " })
            .split(separator: " ").joined(separator: " ")
    }

    /// Apple's free preview clip of this song: the same title by the same artist, closest in length.
    static func previewURL(title: String, artist: String, duration: Double) async -> URL? {
        let clean = FlowerGenome.cleanTitle(title)
        let want = plain(clean)
        let who = plain(artist).split(separator: " ").first.map(String.init)
        guard !want.isEmpty else { return nil }
        var stores: [String] = []
        if let here = Locale.current.region?.identifier.lowercased(), here.count == 2 { stores.append(here) }
        if !stores.contains("us") { stores.append("us") }
        for store in stores {
            let u = url("https://itunes.apple.com/search",
                        ["term": "\(artist) \(clean)", "entity": "song", "limit": "15", "country": store])
            guard let (data, _) = try? await session.data(from: u),
                  let r = try? JSONDecoder().decode(SongResults.self, from: data) else { continue }
            var best: (score: Double, url: URL)?
            for item in r.results {
                guard let link = item.previewUrl, let clip = URL(string: link), let name = item.trackName else { continue }
                let n = plain(FlowerGenome.cleanTitle(name))
                guard n == want || n.hasPrefix(want) || want.hasPrefix(n) else { continue }
                var score = n == want ? 2.0 : 1.0
                if let who, plain(item.artistName ?? "").contains(who) { score += 2 }
                if duration > 0, let ms = item.trackTimeMillis { score += max(0, 1 - abs(ms / 1000 - duration) / 10) }
                if best == nil || score > best!.score { best = (score, clip) }
            }
            if let best { return best.url }
        }
        return nil
    }

    /// The song's tempo, measured from its preview clip (downloaded, measured, then deleted).
    static func tempo(title: String, artist: String, duration: Double) async -> Tempo.Estimate? {
        guard let link = await previewURL(title: title, artist: artist, duration: duration),
              let (file, resp) = try? await session.download(from: link),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vesper-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let clip = dir.appendingPathComponent("clip.m4a")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: clip)
        } catch { return nil }
        return await Task.detached(priority: .utility) { measure(clip) }.value
    }

    private static func measure(_ url: URL) -> Tempo.Estimate? {
        guard let f = try? AVAudioFile(forReading: url) else { return nil }
        let format = f.processingFormat
        let frames = AVAudioFrameCount(min(f.length, AVAudioFramePosition(format.sampleRate * 40)))
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              (try? f.read(into: buf)) != nil, let ch = buf.floatChannelData else { return nil }
        let n = Int(buf.frameLength), c = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for k in 0..<c { let p = ch[k]; for i in 0..<n { mono[i] += p[i] } }
        if c > 1 { let g = 1 / Float(c); for i in 0..<n { mono[i] *= g } }
        return Tempo.estimate(samples: mono, sampleRate: format.sampleRate)
    }
}

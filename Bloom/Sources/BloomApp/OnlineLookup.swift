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
        // A plus sign left as it is would arrive as a space.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    /// The answer to a request. LRCLIB takes only so many at once (skipping through songs is enough) and
    /// then says when to ask again: it is asked again then, twice at most.
    private static func ask(_ r: URLRequest) async -> Data? {
        for left in [2, 1, 0] {
            guard !Task.isCancelled, let (data, reply) = try? await session.data(for: r),
                  let h = reply as? HTTPURLResponse else { return nil }
            if h.statusCode == 200 { return data }
            guard left > 0, h.statusCode == 429 || h.statusCode >= 500 else { return nil }
            let wait = h.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 1
            try? await Task.sleep(for: .seconds(min(max(wait, 0.5), 3)))
        }
        return nil
    }

    private struct LRCLibItem: Decodable {
        let id: Int?
        let trackName: String?
        let artistName: String?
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
        // Letters with marks written one way, as LRCLIB has them.
        let title = title.precomposedStringWithCanonicalMapping, artist = artist.precomposedStringWithCanonicalMapping
        let name = FlowerGenome.cleanTitle(title)
        var q = ["track_name": title, "artist_name": artist]
        if !album.isEmpty { q["album_name"] = album }
        if duration > 0 { q["duration"] = String(Int(duration.rounded())) }
        let exactRequest = URLRequest(url: url("https://lrclib.net/api/get", q), timeoutInterval: 10)
        let searchRequest = URLRequest(url: url("https://lrclib.net/api/search",
                                                ["track_name": name, "artist_name": artist]),
                                       timeoutInterval: 8)
        async let exactReply = ask(exactRequest)
        async let searchReply = ask(searchRequest)

        func timed(_ item: LRCLibItem) -> [LyricPick.Candidate] {
            LyricPick.Candidate.from(synced: item.syncedLyrics.map(LRC.parse) ?? [],
                                file: item.lyricsfile.map(LyricsFile.parse) ?? [], duration: item.duration)
        }

        func search(_ q: [String: String]) async -> [LRCLibItem] {
            let r = URLRequest(url: url("https://lrclib.net/api/search", q), timeoutInterval: 5)
            guard let data = await ask(r) else { return [] }
            return (try? JSONDecoder().decode([LRCLibItem].self, from: data)) ?? []
        }

        var items: [LRCLibItem] = [], silent = false, answered = false
        if let data = await exactReply,
           let item = try? JSONDecoder().decode(LRCLibItem.self, from: data) {
            // Marked as having no singing; sometimes wrongly, so the search has a say.
            silent = item.instrumental == true
            if !silent { items.append(item) }
            // Show it now; the search may still find better timing.
            if let ok = LyricPick.best(timed(item), duration: duration, title: title, artist: artist) { await found(ok.lines, true, false) }
        }
        if let data = await searchReply, let more = try? JSONDecoder().decode([LRCLibItem].self, from: data) {
            answered = true
            // Closest in length first (the order matters only when nothing else decides).
            items += more.enumerated().sorted {
                let a = abs(($0.element.duration ?? 0) - duration), b = abs(($1.element.duration ?? 0) - duration)
                return a != b ? a < b : $0.offset < $1.offset
            }.map(\.element)
        }
        // The search gives the exact match again: it is one upload, not two.
        var known = Set<Int>()
        items = items.filter { $0.id.map { known.insert($0).inserted } ?? true }
        // Nothing timed by that artist: look under the first of several names, then under the title alone.
        // (Not when LRCLIB doesn't answer: Music's own lyrics are waiting.)
        if answered, !silent, !items.contains(where: { $0.syncedLyrics?.isEmpty == false || $0.lyricsfile?.isEmpty == false }) {
            func same(_ i: LRCLibItem, anyScript: Bool) -> Bool {
                LyricPick.isSong(title: title, artist: artist, duration: duration, anyScript: anyScript,
                                 found: (i.trackName ?? "", i.artistName ?? "", i.duration))
            }
            let first = artist.components(separatedBy: CharacterSet(charactersIn: ",&、/;"))[0].trimmingCharacters(in: .whitespaces)
            var more = first.isEmpty || first == artist ? []
                : await search(["track_name": name, "artist_name": first]).filter { same($0, anyScript: true) }
            if more.isEmpty {
                let titled = await search(["track_name": name]).filter { same($0, anyScript: true) }
                more = titled.filter { same($0, anyScript: false) }
                // Apple's American store has most songs under the names LRCLIB knows them by.
                if more.isEmpty, duration > 0, let store = await songs("\(name) \(artist)", store: "us", limit: 3).first(where: {
                    abs(($0.trackTimeMillis ?? 0) / 1000 - duration) <= 1.5 && !LyricPick.isInstrumental(title: $0.trackName ?? "")
                }), let t = store.trackName, let a = store.artistName {
                    more = await search(["track_name": FlowerGenome.cleanTitle(t), "artist_name": a]).filter {
                        LyricPick.isSong(title: t, artist: a, duration: duration, found: ($0.trackName ?? "", $0.artistName ?? "", $0.duration))
                    }
                    // And those found by title that are by the artist it names.
                    more += titled.filter {
                        LyricPick.isSong(title: title, artist: a, duration: duration, anyScript: false,
                                         found: ($0.trackName ?? "", $0.artistName ?? "", $0.duration))
                    }
                }
                // Or the same title by someone whose name is in another script.
                if more.isEmpty { more = titled }
            }
            items += more.filter { $0.id.map { known.insert($0).inserted } ?? true }
        }
        guard !Task.isCancelled else { return }                          // another song plays by now
        // No singing, unless at least two people have timed its words.
        if silent, items.filter({ $0.syncedLyrics?.isEmpty == false && abs(($0.duration ?? 0) - duration) <= 4 }).count < 2 {
            await found([], false, true); return
        }
        let candidates = items.flatMap(timed)
        let pick = await Task.detached(priority: .userInitiated) { LyricPick.best(candidates, duration: duration, title: title, artist: artist) }.value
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

    /// Songs in Apple's store of a country, best match first.
    private static func songs(_ term: String, store: String, limit: Int) async -> [SongResults.R] {
        let u = url("https://itunes.apple.com/search", ["term": term, "entity": "song", "limit": "\(limit)", "country": store])
        guard let (data, _) = try? await session.data(for: URLRequest(url: u, timeoutInterval: 6)) else { return [] }
        return (try? JSONDecoder().decode(SongResults.self, from: data))?.results ?? []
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
            var best: (score: Double, url: URL)?
            for item in await songs("\(artist) \(clean)", store: store, limit: 15) {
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

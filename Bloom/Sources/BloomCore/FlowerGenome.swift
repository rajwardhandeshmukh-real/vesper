import Foundation

/// Small deterministic random generator, so one title always grows the same flower.
public struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    public mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
}

/// Everything about a flower's shape, derived only from the song title.
public struct FlowerGenome: Equatable {
    public struct Ring: Equatable {
        public var petalCount: Int
        public var length: Float        // petal length (scene units)
        public var width: Float         // petal half-width relative to length
        public var curl: Float          // backward roll of the tip
        public var tilt: Float          // radians away from the flower's axis
        public var cup: Float           // how much the petal cups across its width
        public var tipSharpness: Float  // 0.6 round … 2.2 pointed
        public var twist: Float         // ring rotation offset
        public var letters: [Character]
    }

    public let seed: UInt64
    public let title: String
    public let rings: [Ring]
    public let filamentCount: Int
    public let glyphs: [Character]
    public let stemBend: Float
    public let leafCount: Int
    /// Set when the previous song grew the same kind of flower, so back-to-back songs always differ.
    public var forcedKind: FlowerKind? = nil

    public static func cleanTitle(_ raw: String) -> String {
        var s = raw
        // Drop (...) and [...] parts: "(feat. X)", "[Live]", "(Remastered)".
        s = s.replacingOccurrences(of: #"\s*[\(\[（【［][^\)\]）】］]*[\)\]）】］]"#, with: "", options: .regularExpression)
        // Drop " - Remastered 2011", " - Live at ...", " - Radio Edit" style suffixes.
        s = s.replacingOccurrences(
            of: #"\s+-\s+.*\b(remaster(ed)?|live|version|edit|mix|mono|stereo|demo|acoustic|feat|from|bonus)\b.*$"#,
            with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: #"\s+(feat\.?|ft\.)\s.*$"#, with: "",
                                   options: [.regularExpression, .caseInsensitive])
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
    }

    /// 0…25 for any character (Latin letters map to a…z, others by code point).
    static func value(_ c: Character) -> Float {
        let lower = c.lowercased()
        let scalar = lower.unicodeScalars.first!.value
        if (97...122).contains(scalar) { return Float(scalar - 97) }
        return Float(scalar % 26)
    }

    static func words(of title: String) -> [[Character]] {
        title.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" }).compactMap { w in
            let kept = w.filter { ch in
                ch.unicodeScalars.contains { $0.properties.isAlphabetic || $0.properties.numericType != nil }
            }
            return kept.isEmpty ? nil : Array(kept)
        }
    }

    public static func from(title raw: String) -> FlowerGenome {
        let cleaned = cleanTitle(raw)
        var wordList = words(of: cleaned)
        if wordList.isEmpty { wordList = words(of: "Vesper") }
        let seed = fnv1a(cleaned.lowercased().isEmpty ? raw : cleaned.lowercased())
        var rng = SplitMix64(seed: seed)

        // Outer ring = first word. Keep at most 6 rings.
        var ringWords = Array(wordList.prefix(6))
        var k = 1
        while ringWords.count < 3 {
            // Short titles: grow extra inner rings from the same letters, rotated.
            let base = ringWords[ringWords.count - 1]
            let shift = k % max(base.count, 1)
            var rotated = Array(base[shift...] + base[..<shift])
            let delta = Int(rng.next() % 3) - 1   // -1, 0 or +1 petals
            if delta > 0, let first = rotated.first { rotated.append(first) }
            if delta < 0, rotated.count > 3 { rotated.removeLast() }
            ringWords.append(rotated)
            k += 1
        }

        let n = ringWords.count
        var rings: [Ring] = []
        for (i, letters) in ringWords.enumerated() {
            let depth = n > 1 ? Float(i) / Float(n - 1) : 0          // 0 outer … 1 inner
            let vals = letters.map(value)
            let avg = vals.reduce(0, +) / Float(vals.count)
            let v0 = vals[0], v1 = vals[min(1, vals.count - 1)], v2 = vals[min(2, vals.count - 1)]
            let vLast = vals[vals.count - 1]
            let length = (1.05 - 0.55 * depth) * (0.85 + 0.30 * avg / 25)
            rings.append(Ring(
                petalCount: min(max(letters.count, 3), 12),
                length: length,
                width: 0.24 + 0.20 * v0 / 25,
                curl: -0.25 + 0.85 * v1 / 25,
                tilt: (1.35 - 0.95 * depth) + (rng.unit() - 0.5) * 0.18,
                cup: 0.10 + 0.40 * v2 / 25,
                tipSharpness: 0.6 + 1.6 * vLast / 25,
                twist: rng.range(0, .pi * 2),
                letters: letters))
        }

        let letterCount = wordList.reduce(0) { $0 + $1.count }
        var glyphs = Array(wordList.joined().prefix(24)).map { $0.uppercased().first ?? $0 }
        if glyphs.isEmpty { glyphs = Array("INKBLOOM") }
        return FlowerGenome(
            seed: seed, title: cleaned, rings: rings,
            filamentCount: min(max(5 + letterCount / 3, 5), 14),
            glyphs: glyphs,
            stemBend: rng.range(-0.35, 0.35),
            leafCount: 2 + Int(seed % 2))
    }
}

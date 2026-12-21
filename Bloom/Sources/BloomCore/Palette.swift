import Foundation
import CoreGraphics
import simd

public struct RGB: Codable, Equatable, Hashable {
    public var r: Float, g: Float, b: Float
    public init(_ r: Float, _ g: Float, _ b: Float) { self.r = r; self.g = g; self.b = b }
    public init(hex: UInt32) {
        self.init(Float((hex >> 16) & 0xFF) / 255, Float((hex >> 8) & 0xFF) / 255, Float(hex & 0xFF) / 255)
    }
    public var simd: SIMD3<Float> { SIMD3(r, g, b) }
    public init(_ v: SIMD3<Float>) { self.init(v.x, v.y, v.z) }

    public var hsb: (h: Float, s: Float, b: Float) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h: Float = 0
        if d > 1e-6 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }

    public static func hsb(_ h: Float, _ s: Float, _ v: Float) -> RGB {
        let hh = (h - floor(h)) * 6, i = Int(hh) % 6, f = hh - floor(hh)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(v, t, p)
        case 1: return RGB(q, v, p)
        case 2: return RGB(p, v, t)
        case 3: return RGB(p, q, v)
        case 4: return RGB(t, p, v)
        default: return RGB(v, p, q)
        }
    }

    public func mix(_ o: RGB, _ t: Float) -> RGB { RGB(simd_mix(simd, o.simd, SIMD3(repeating: t))) }
    public var luminance: Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

public enum Palette {
    /// Dominant colours of an image, most important first (k-means on a small thumbnail).
    public static func extract(from image: CGImage, count: Int = 5) -> [RGB] {
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var pts: [SIMD3<Float>] = []
        pts.reserveCapacity(side * side)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pts.append(SIMD3(Float(pixels[i]), Float(pixels[i + 1]), Float(pixels[i + 2])) / 255)
        }
        // Start from colours far apart from each other, so a small bright accent (a red sticker on a
        // white cover) gets a cluster of its own instead of being averaged into the rest.
        let mean = pts.reduce(SIMD3<Float>.zero, +) / Float(pts.count)
        var centers = [pts.min { simd_distance_squared($0, mean) < simd_distance_squared($1, mean) }!]
        var nearest = pts.map { simd_distance_squared($0, centers[0]) }
        while centers.count < count + 3 {
            let i = nearest.indices.max { nearest[$0] < nearest[$1] }!
            if nearest[i] < 0.004 { break }
            centers.append(pts[i])
            for j in pts.indices { nearest[j] = min(nearest[j], simd_distance_squared(pts[j], pts[i])) }
        }
        let k = centers.count
        var sizes = [Int](repeating: 0, count: k)
        for _ in 0..<12 {
            var sums = [SIMD3<Float>](repeating: .zero, count: k)
            sizes = [Int](repeating: 0, count: k)
            for p in pts {
                var best = 0, bestD = Float.greatestFiniteMagnitude
                for (k, c) in centers.enumerated() {
                    let d = simd_distance_squared(p, c)
                    if d < bestD { bestD = d; best = k }
                }
                sums[best] += p; sizes[best] += 1
            }
            for c in 0..<k where sizes[c] > 0 { centers[c] = sums[c] / Float(sizes[c]) }
        }
        // Rank by size, nudged towards colourful clusters so a small bright accent still shows up;
        // specks under 1.5% of the picture are left out.
        let minSize = max(1, pts.count * 3 / 200)
        let ranked = (0..<k).filter { sizes[$0] >= minSize }.sorted { a, b in
            let sa = Float(sizes[a]) * (0.5 + RGB(centers[a]).hsb.s)
            let sb = Float(sizes[b]) * (0.5 + RGB(centers[b]).hsb.s)
            return sa > sb
        }
        return ranked.prefix(count).map { RGB(centers[$0]) }
    }

    /// Colours for songs with no artwork, picked from the album name.
    public static func fallback(seed: UInt64) -> [RGB] {
        var rng = SplitMix64(seed: seed)
        let h = rng.unit()
        return [RGB.hsb(h, 0.65, 0.55), RGB.hsb(h + 0.08, 0.45, 0.75), RGB.hsb(h - 0.1, 0.7, 0.3),
                RGB.hsb(h + 0.5, 0.35, 0.8), RGB.hsb(h + 0.2, 0.5, 0.45)]
    }
}

/// The flower's colours, worked out from the album palette.
public struct FlowerColors: Equatable {
    public var band: RGB, deepBand: RGB, margin: RGB, spot: RGB, throat: RGB
    public var filament: RGB, anther: RGB, stem: RGB, leaf: RGB, glyph: RGB, glow: RGB
    /// Colour of the flower's heart: a second album colour, so the petals shade from one to the other.
    public var inner: RGB = RGB(0.5, 0.1, 0.3)

    public init(palette: [RGB]) {
        let pal = palette.isEmpty ? Palette.fallback(seed: 1) : palette
        // The band uses the most colourful palette entry, kept rich enough to read as a flower.
        let vivid = pal.max { $0.hsb.s * (0.4 + $0.hsb.b) < $1.hsb.s * (0.4 + $1.hsb.b) }!
        let (h, s, _) = vivid.hsb
        let sat = max(s, 0.55)
        band = .hsb(h, sat, 0.78)
        deepBand = .hsb(h + 0.015, min(sat + 0.15, 1), 0.42)
        margin = .hsb(h, 0.10, 0.98)
        spot = .hsb(h + 0.03, min(sat + 0.2, 1), 0.28)
        throat = RGB(1.0, 0.96, 0.86)
        filament = RGB(0.80, 0.90, 0.74)
        anther = RGB(0.93, 0.42, 0.12)
        stem = RGB(0.13, 0.36, 0.14)
        leaf = RGB(0.10, 0.40, 0.17)
        glyph = .hsb(h, 0.25, 1.0)
        glow = .hsb(h, 0.6, 1.0)
        // Second colour: the most colourful palette entry with a clearly different hue.
        let others = pal.filter { c in
            let d = abs(c.hsb.h - h); return min(d, 1 - d) > 0.06 && c.hsb.s > 0.2
        }
        if let second = others.max(by: { $0.hsb.s * (0.4 + $0.hsb.b) < $1.hsb.s * (0.4 + $1.hsb.b) }) {
            let (h2, s2, _) = second.hsb
            inner = .hsb(h2, max(s2, 0.6), 0.62)
        } else {
            inner = .hsb(h + 0.94, min(sat + 0.1, 1), 0.5)       // a deeper, slightly shifted heart
        }
    }
}

import Foundation
import simd

/// The kinds of flower Vesper can grow. The song title picks one, then shapes it.
public enum FlowerKind: String, CaseIterable, Sendable {
    case rose, peony, lotus, dahlia, ranunculus, anemone, lily, camellia, cosmos
}

/// One petal, in its own frame: the base sits at the origin, +Y is the flower's axis,
/// +Z points away from the centre and +X runs across the petal.
struct PetalSpec {
    var azimuth: Float = 0       // where round the flower it grows
    var height: Float = 0        // height of its base on the flower head
    var baseRadius: Float = 0.02 // distance of its base from the centre
    var length: Float = 0.8
    var spread: Float = 1.0      // half-angle of the outline fan: wide = round petal, narrow = slender
    var q: Float = 2             // outline: 1 pointed tip … 3 round
    var p: Float = 0.5           // outline fullness
    var notch: Float = 0         // dip in the middle of the tip (cosmos)
    var ruffle: Float = 0        // wavy edge
    var ruffleFreq: Float = 9
    var tilt: Float = 1          // opening angle from the axis at the base
    var curl: Float = 0          // extra bend towards the tip (+ rolls back, − curls in)
    var cup: Float = 0.3         // how much the sides curve up
    var wrap: Float = 0          // 0…1, how much it wraps round the centre (rose bud)
    var depth: Float = 0         // 0 outermost … 1 the heart
    var phase: Float = 0
    var spots: Float = 0         // lily freckles
}

enum CenterKind {
    case none
    case stamens(count: Int, length: Float, disc: Float, dark: Bool)
    case pod(radius: Float)
    case disc(radius: Float, dome: Float, green: Bool)
    case lilyStamens
}

/// Everything needed to build one flower.
struct FlowerPlan {
    var kind: FlowerKind
    var petals: [PetalSpec]           // outermost first: that is the order they fall in
    var center: CenterKind
    var headTilt: Float
    var sepalCount: Int
    var leafCount: Int
    var stemBend: Float

    static func make(_ g: FlowerGenome) -> FlowerPlan {
        var rng = SplitMix64(seed: g.seed ^ 0xF10E_5EED)
        let kind = g.kind
        let letters = max(g.title.filter(\.isLetter).count, 4)
        func j(_ x: Float, _ amount: Float = 0.08) -> Float { x * (1 + rng.range(-amount, amount)) }
        var petals: [PetalSpec] = []
        let golden: Float = 2.399963
        let rot0 = rng.range(0, 2 * .pi)

        // Golden-angle spiral, like real roses and dahlias: petal i sits 137.5° on from petal i−1.
        func spiral(_ n: Int, _ make: (Float) -> PetalSpec) {
            for i in 0..<n {
                let f = Float(i) / Float(max(n - 1, 1))
                var s = make(f)
                s.azimuth = rot0 + Float(i) * golden
                s.depth = f
                s.phase = rng.range(0, 6.28)
                petals.append(s)
            }
        }
        // Whorls, like lotus, lily and camellia: rings of petals, each ring offset half a petal.
        func rings(_ counts: [Int], _ make: (Int, Float) -> PetalSpec) {
            for (r, n) in counts.enumerated() {
                let f = Float(r) / Float(max(counts.count - 1, 1))
                for i in 0..<n {
                    var s = make(r, f)
                    s.azimuth = rot0 + (Float(i) + (r % 2 == 0 ? 0 : 0.5)) / Float(n) * 2 * .pi + rng.range(-0.06, 0.06)
                    s.depth = f
                    s.phase = rng.range(0, 6.28)
                    petals.append(s)
                }
            }
        }

        var center = CenterKind.none
        var headTilt: Float = 0.6
        switch kind {
        case .rose:
            // A full garden rose: wide ruffled outer petals rolled back, a tight spiral bud inside.
            spiral(26 + letters % 12) { f in
                PetalSpec(baseRadius: 0.012 + 0.05 * (1 - f), length: j(0.95) * (1 - 0.62 * pow(f, 0.8)),
                          spread: 1.18 - 0.28 * f, q: 2.3, p: 0.42,
                          ruffle: 0.05 + 0.08 * (1 - f), ruffleFreq: j(9, 0.25),
                          tilt: 1.12 - 1.0 * pow(f, 0.62), curl: 0.75 * pow(1 - f, 2) - 0.3 * f,
                          cup: 0.7 + 1.3 * f, wrap: 0.12 + 0.8 * pow(f, 1.2))
            }
            headTilt = 0.58
        case .peony:
            spiral(40 + letters % 10) { f in
                PetalSpec(baseRadius: 0.02 + 0.07 * (1 - f), length: j(0.9) * (1 - 0.45 * f),
                          spread: 1.3 - 0.2 * f, q: 2.6, p: 0.32,
                          ruffle: 0.13 + 0.07 * f, ruffleFreq: j(13, 0.3),
                          tilt: 1.5 - 1.05 * pow(f, 0.8), curl: 0.5 * pow(1 - f, 2),
                          cup: 0.55 + 0.9 * f, wrap: 0.35 * f)
            }
            center = .stamens(count: 30, length: 0.12, disc: 0.05, dark: false)
            headTilt = 0.62
        case .lotus:
            rings([8, 8, 6]) { r, _ in
                PetalSpec(baseRadius: 0.1 - 0.025 * Float(r), length: j([0.95, 0.86, 0.7][r]),
                          spread: 0.78, q: 1.35, p: 0.65, ruffle: 0.01, ruffleFreq: 6,
                          tilt: [0.98, 0.62, 0.3][r], curl: -0.1, cup: 1.1)
            }
            center = .pod(radius: 0.13)
            headTilt = 0.72
        case .dahlia:
            spiral(56 + letters % 20) { f in
                PetalSpec(height: -0.02 * (1 - f), baseRadius: 0.03 + 0.05 * (1 - f),
                          length: j(0.8) * (1 - 0.55 * f), spread: 0.34, q: 1.25, p: 0.72,
                          ruffle: 0.0, tilt: 0.2 + 1.55 * pow(1 - f, 0.85), curl: 0.15, cup: 2.6)
            }
            headTilt = 0.55
        case .ranunculus:
            spiral(60 + letters % 16) { f in
                PetalSpec(baseRadius: 0.015 + 0.05 * (1 - f), length: j(0.6) * (1 - 0.5 * f) + 0.04,
                          spread: 1.15, q: 2.4, p: 0.4, ruffle: 0.02, ruffleFreq: 8,
                          tilt: 1.35 - 1.05 * pow(f, 0.7), curl: 0.1, cup: 1.2 + 0.8 * f, wrap: 0.25 + 0.5 * f)
            }
            center = .disc(radius: 0.05, dome: 0.8, green: true)
            headTilt = 0.6
        case .anemone:
            rings([6, 6]) { r, _ in
                PetalSpec(baseRadius: 0.1, length: j([0.95, 0.85][r]), spread: 1.0, q: 2.6, p: 0.32,
                          ruffle: 0.04, ruffleFreq: 7, tilt: [1.32, 1.18][r], curl: 0.12, cup: 0.35)
            }
            center = .stamens(count: 46, length: 0.1, disc: 0.12, dark: true)
            headTilt = 0.78
        case .lily:
            rings([3, 3]) { r, _ in
                PetalSpec(baseRadius: 0.04, length: j([1.05, 0.98][r]), spread: [0.45, 0.6][r], q: 1.0, p: 0.95,
                          ruffle: 0.025, ruffleFreq: 16, tilt: 0.55, curl: 2.1, cup: 0.7, spots: 1)
            }
            center = .lilyStamens
            headTilt = 0.45
        case .camellia:
            rings([7, 7, 6, 5]) { r, _ in
                PetalSpec(baseRadius: 0.08 - 0.015 * Float(r), length: j([0.85, 0.75, 0.6, 0.45][r]),
                          spread: 1.1, q: 2.3, p: 0.38, ruffle: 0.03, ruffleFreq: 7,
                          tilt: [1.38, 1.1, 0.8, 0.45][r], curl: 0.1, cup: 0.6 + 0.2 * Float(r), wrap: 0.1 * Float(r))
            }
            center = .stamens(count: 40, length: 0.14, disc: 0.05, dark: false)
            headTilt = 0.7
        case .cosmos:
            rings([8 + letters % 4]) { _, _ in
                PetalSpec(baseRadius: 0.12, length: j(0.95), spread: 0.5, q: 2.0, p: 0.55, notch: 0.12,
                          ruffle: 0.03, ruffleFreq: 5, tilt: 1.48, curl: 0.08, cup: 0.25)
            }
            center = .disc(radius: 0.15, dome: 0.35, green: false)
            headTilt = 0.8
        }
        return FlowerPlan(kind: kind, petals: petals, center: center, headTilt: headTilt,
                          sepalCount: 5, leafCount: 2 + Int((g.seed >> 7) % 3), stemBend: g.stemBend)
    }
}

public extension FlowerGenome {
    /// This title's flower, but never the same kind as `previous`.
    func avoiding(_ previous: FlowerKind?) -> FlowerGenome {
        guard let previous, kind == previous else { return self }
        var g = self
        let all = FlowerKind.allCases
        g.forcedKind = all[(all.firstIndex(of: previous)! + 1 + Int(seed % 7)) % all.count]
        if g.forcedKind == previous { g.forcedKind = all[(all.firstIndex(of: previous)! + 1) % all.count] }
        return g
    }

    /// Which kind of flower this title grows.
    var kind: FlowerKind {
        if let forcedKind { return forcedKind }
        var r = SplitMix64(seed: seed ^ 0x6B1D)
        return FlowerKind.allCases[Int(r.next() % UInt64(FlowerKind.allCases.count))]
    }
}

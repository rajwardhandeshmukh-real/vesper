import Testing
import Foundation
import SceneKit
import simd
@testable import BloomCore

/// The stem: it bends into the bloom, every kind of flower has its own, and nothing else is disturbed.
@Suite struct StemTests {
    static let words = WordTexture.glowWords(title: "Test Song", seed: 1)
    static func flower(_ kind: FlowerKind, title: String = "Test Song", palette: UInt64 = 1) -> FlowerNode {
        var g = FlowerGenome.from(title: title)
        g.forcedKind = kind
        return FlowerNode(genome: g, colors: FlowerColors(palette: Palette.fallback(seed: palette)), words: words)
    }
    static func floats(_ g: SCNGeometry, _ semantic: SCNGeometrySource.Semantic, _ per: Int) -> [[Float]] {
        guard let s = g.sources(for: semantic).first else { return [] }
        return s.data.withUnsafeBytes { raw in
            (0..<s.vectorCount).map { i in (0..<per).map { raw.load(fromByteOffset: s.dataOffset + i * s.dataStride + $0 * 4, as: Float.self) } }
        }
    }
    /// The meshes of the stem and its leaves: those outside the bloom.
    static func greens(_ f: FlowerNode) -> [SCNGeometry] { f.childNodes.filter { $0 !== f.headPivot }.compactMap(\.geometry) }

    @Test(arguments: FlowerKind.allCases) func neckBendsIntoTheBloom(_ kind: FlowerKind) throws {
        let f = Self.flower(kind), line = try #require(f.stemLine)
        let axis = f.headPivot.simdOrientation.act(SIMD3(0, 1, 0))
        #expect(simd_length(line.point(0)) < 1e-4)                       // starts where the petals do
        #expect(simd_dot(line.up(0), axis) > 0.995)                      // …and runs the way the bloom looks
        #expect(line.up(1.6).y > 0.95)                                   // upright further down
        #expect(line.point(StemLine.length).y < -3)
        // No kinks anywhere.
        for i in 1..<200 {
            let a = line.up(Float(i - 1) / 200 * StemLine.length), b = line.up(Float(i) / 200 * StemLine.length)
            #expect(simd_dot(a, b) > 0.99)
        }
    }

    @Test(arguments: FlowerKind.allCases) func meshesAreSound(_ kind: FlowerKind) {
        let f = Self.flower(kind)
        #expect(Self.greens(f).count == 2)                               // tubes, and leaves
        var total = 0
        for g in Self.greens(f) {
            for (s, n) in [(SCNGeometrySource.Semantic.vertex, 3), (.normal, 3), (.color, 4), (.texcoord, 2)] {
                #expect(Self.floats(g, s, n).allSatisfy { $0.allSatisfy(\.isFinite) })
            }
            total += g.sources(for: .vertex)[0].vectorCount
        }
        #expect(total < 25_000)
    }

    /// Rows of words close up round every stalk: where a ring of a tube meets itself, the texture is a whole
    /// number of rows on.
    @Test(arguments: FlowerKind.allCases) func wordsHaveNoSeam(_ kind: FlowerKind) throws {
        let f = Self.flower(kind)
        let tube = try #require(Self.greens(f).first { $0.materials.first === f.stemWords })
        let p = Self.floats(tube, .vertex, 3), t = Self.floats(tube, .texcoord, 2)
        var seams = 0
        for i in p.indices {
            for sides in [6, 8, 10, 16, 20] where i + sides < p.count && (0..<3).allSatisfy({ abs(p[i][$0] - p[i + sides][$0]) < 1e-6 }) {
                let rows = (t[i + sides][1] - t[i][1]) * Float(WordTexture.rows)
                #expect(abs(rows - rows.rounded()) < 0.01 && rows > 1.5)
                seams += 1
            }
        }
        #expect(seams > 150)
    }

    @Test func everyKindStandsOnItsOwnStem() {
        let sizes = FlowerKind.allCases.map { k in Self.greens(Self.flower(k)).map { $0.sources(for: .vertex)[0].vectorCount } }
        #expect(Set(sizes).count == FlowerKind.allCases.count)
    }

    /// New colours for a song (its cover arrives) must not move a single leaf.
    @Test(arguments: [FlowerKind.rose, .lily, .cosmos]) func sameTitleSameStem(_ kind: FlowerKind) {
        let a = Self.greens(Self.flower(kind, palette: 1)), b = Self.greens(Self.flower(kind, palette: 9))
        for (x, y) in zip(a, b) { #expect(x.sources(for: .vertex)[0].data == y.sources(for: .vertex)[0].data) }
        let other = Self.greens(Self.flower(kind, title: "Another Song"))
        #expect(a[0].sources(for: .vertex)[0].data != other[0].sources(for: .vertex)[0].data)
    }

    /// The lyrics' ring hugs the petals, not the leaves under them.
    @Test(arguments: FlowerKind.allCases) func leavesLeaveTheLyricRingAlone(_ kind: FlowerKind) {
        let f = Self.flower(kind)
        var reach: Float = 0
        f.headPivot.enumerateHierarchy { n, _ in
            guard let g = n.geometry else { return }
            for v in Self.floats(g, .vertex, 3) {
                let p = n.simdConvertPosition(SIMD3(v[0], v[1], v[2]), to: f)
                reach = max(reach, simd_length(SIMD2(p.x, p.z)))
            }
        }
        #expect((f.bloomRings.map(\.r).max() ?? 9) <= reach + 1e-3)
        #expect(f.bloomFrame.radius < 1.6)
    }
}

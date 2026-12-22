import Testing
import Foundation
import SceneKit
import simd
@testable import BloomCore

/// The bud beside the flower opens through the song, as the big flower loses its petals.
@Suite struct LittleBloomTests {
    /// Every vertex of a node and all it holds, in the flower's own space.
    static func points(_ node: SCNNode, in f: FlowerNode) -> [SIMD3<Float>] {
        var out: [SIMD3<Float>] = []
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry else { return }
            for v in StemTests.floats(g, .vertex, 3) { out.append(n.simdConvertPosition(SIMD3(v[0], v[1], v[2]), to: f)) }
        }
        return out
    }
    static func scene(_ title: String, kind: FlowerKind? = nil) -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        var g = FlowerGenome.from(title: title)
        g.forcedKind = kind
        b.show(genome: g, palette: Palette.fallback(seed: 9))
        for _ in 0..<(30 * 6) { b.frame(dt: 1 / 30) }
        return b
    }

    /// Shut it is a bud, open it is a flower: wider than the bud, and far smaller than the big one.
    @Test(arguments: FlowerKind.allCases) func aBudBecomesASmallFlower(_ kind: FlowerKind) throws {
        let f = StemTests.flower(kind), plan = StemPlan.of(kind).bud
        #expect(f.bud.open == 0)
        func reach() -> Float { Self.points(f.bud.petalNode, in: f).map { f.bud.distanceFromAxis($0) }.max() ?? 0 }
        let shut = reach()
        #expect(shut > plan.radius * 0.7 && shut < plan.radius * 1.35, "shut: \(shut)")
        f.bud.shape(1)
        let open = reach(), big = f.bloomRings.map(\.r).max() ?? 0
        #expect(open > 0.17 && open > shut * 1.7, "open: \(open)")
        #expect(open < big * 0.5, "open: \(open), the big one: \(big)")
    }

    @Test(arguments: FlowerKind.allCases) func itsMeshesAreSoundAllTheWay(_ kind: FlowerKind) {
        let f = StemTests.flower(kind)
        for i in 0...10 {
            f.bud.shape(Float(i) / 10)
            var total = 0
            f.bud.enumerateHierarchy { n, _ in
                guard let g = n.geometry else { return }
                let all = [(SCNGeometrySource.Semantic.vertex, 3), (.normal, 3), (.color, 4), (.texcoord, 2)]
                for (s, per) in n === f.bud.veil ? [all[0]] : all {
                    let v = StemTests.floats(g, s, per)
                    #expect(!v.isEmpty && v.allSatisfy { $0.allSatisfy(\.isFinite) })
                }
                total += g.sources(for: .vertex)[0].vectorCount
            }
            #expect(total < 13_000)
        }
    }

    /// The light on a petal depends on which way it faces: that must be true of its shape, shut or open.
    @Test(arguments: FlowerKind.allCases) func itsPetalsKnowWhichWayTheyFace(_ kind: FlowerKind) throws {
        let f = StemTests.flower(kind)
        for o: Float in [0, 0.5, 1] {
            f.bud.shape(o)
            let g = try #require(f.bud.petalNode.geometry)
            func all(_ s: SCNGeometrySource.Semantic) -> [SIMD3<Float>] { StemTests.floats(g, s, 3).map { SIMD3($0[0], $0[1], $0[2]) } }
            let p = all(.vertex), n = all(.normal)
            #expect(n.allSatisfy { abs(simd_length($0) - 1) < 1e-3 })
            let idx = g.elements[0].data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
            // By how much of the petals it is, not by piece; and apart, the middle of each petal, away from the
            // thin slivers down its two sides where its edge runs into the base.
            var right: Float = 0, seen: Float = 0, midRight: Float = 0, mid: Float = 0
            let wide = LittleBloom.cols + 1, petals = min(f.plan.petals.count, f.bud.petalCount) * (LittleBloom.rows + 1) * wide
            for t in stride(from: 0, to: idx.count, by: 3) {
                let a = Int(idx[t]), b = Int(idx[t + 1]), c = Int(idx[t + 2]), face = simd_cross(p[b] - p[a], p[c] - p[a])
                let size = simd_length(face)
                guard size > 1e-9 else { continue }
                seen += size
                let isTrue = abs(simd_dot(face / size, simd_normalize(n[a] + n[b] + n[c]))) > 0.7
                if isTrue { right += size }
                guard min(a, b, c) < petals, (6...12).contains(a % wide), (6...12).contains(b % wide), (6...12).contains(c % wide) else { continue }
                mid += size
                if isTrue { midRight += size }
            }
            #expect(right > 0.8 * seen, "\(right / seen) of it at \(o)")
            #expect(mid > 0 && midRight > 0.97 * mid, "\(midRight / mid) of the middle at \(o)")
        }
    }

    /// It unfolds: from one moment to the next nothing ever jumps.
    @Test(arguments: FlowerKind.allCases) func itOpensSmoothly(_ kind: FlowerKind) {
        let f = StemTests.flower(kind)
        var last = Self.points(f.bud, in: f)
        for i in 1...100 {
            f.bud.shape(Float(i) / 100)
            let now = Self.points(f.bud, in: f)
            #expect(now.count == last.count)
            let moves = zip(now, last).map { simd_distance($0, $1) }, most = moves.max() ?? 0
            #expect(most < 0.03, "at \(i) %: \(most), point \(moves.firstIndex(of: most) ?? -1) of \(moves.count)")
            last = now
        }
    }

    /// Open, it has room: clear of the leaves, of its own flower's stem and of the big petals, however they turn.
    @Test(arguments: FlowerKind.allCases, ["Test Song", "Vesper", "Bound 2"]) func itHasRoomToOpen(_ kind: FlowerKind, _ title: String) throws {
        let f = StemTests.flower(kind, title: title), line = try #require(f.stemLine)
        f.bud.shape(1)
        let small = Self.points(f.bud.petalNode, in: f)
        // The big petals sweep round their own axis: only the height along it and the distance from it matter.
        func swept(_ p: SIMD3<Float>) -> SIMD2<Float> {
            let q = f.headPivot.simdOrientation.inverse.act(p)
            return SIMD2(simd_length(SIMD2(q.x, q.z)), q.y)
        }
        let big = Set(f.petals.flatMap { Self.points($0.node, in: f) }.map { (swept($0) * 50).rounded(.toNearestOrAwayFromZero) }).map { $0 / 50 }
        let toBig = small.map(swept).map { p in big.map { simd_distance($0, p) }.min()! }.min()!
        #expect(toBig > 0.04, "\(toBig) from the big petals")
        let stem = line.path(from: 0, to: StemLine.length, steps: 200)
        let toStem = small.map { p in stem.map { simd_distance($0, p) }.min()! }.min()!
        #expect(toStem > 0.07, "\(toStem) from the stem")
        let blades = try #require(StemTests.greens(f).first { $0.materials.first !== f.stemWords })
        let leaves = StemTests.floats(blades, .vertex, 3).map { SIMD3($0[0], $0[1], $0[2]) }
        let crossed = small.filter { p in leaves.contains { simd_distance_squared($0, p) < 0.02 * 0.02 } }.count
        #expect(Float(crossed) < 0.04 * Float(small.count), "\(crossed) of \(small.count) points are in a leaf")
    }

    /// The dragons keep clear of what they are told the flower measures: that takes in the bud, at every
    /// stage of its opening.
    @Test(arguments: FlowerKind.allCases) func theDragonsKnowHowFarItOpens(_ kind: FlowerKind) {
        let f = StemTests.flower(kind)
        for o: Float in [0, 0.3, 0.6, 0.85, 1] {
            f.bud.shape(o)
            // They look a little above and below themselves too (see BloomScene.clearance).
            let over = Self.points(f.bud, in: f).map { p in
                simd_length(SIMD2(p.x, p.z)) - max(f.profile.at(p.y - 0.06), f.profile.at(p.y), f.profile.at(p.y + 0.06))
            }.max() ?? 9
            #expect(over < 0.02, "at \(o) it stands \(over) further out")
        }
    }

    /// Not one claw, blade, horn or tail fin of a dragon touches the flower or the small one beside it, wide
    /// open, wherever they fly, through beats and a burst.
    @Test(arguments: FlowerKind.allCases) func noPartOfADragonTouchesIt(_ kind: FlowerKind) {
        let b = Self.scene("Keep Clear", kind: kind), f = b.flower!
        f.bud.shape(1)
        // The hard parts keep their shape, so they are read once. (The skin is made anew every frame, but the
        // blades and legs on it stand out further than it does.)
        struct Part { let node: SCNNode, points: [SIMD3<Float>] }
        var parts: [Part] = []
        for d in b.dragons {
            d.enumerateHierarchy { n, _ in
                guard let g = n.geometry, !(g is SCNSphere) else { return }
                let v = StemTests.floats(g, .vertex, 3)
                parts.append(Part(node: n, points: stride(from: 0, to: v.count, by: 4).map { SIMD3(v[$0][0], v[$0][1], v[$0][2]) }))
            }
        }
        #expect(parts.count > 60)
        var nearest: Float = 9, at = ""
        for i in 0..<(30 * 40) {
            if i % 15 == 0 { b.beat(strength: 1) }
            if i == 30 * 20 { b.drop() }
            autoreleasepool { b.frame(dt: 1 / 30) }
            guard i % 12 == 0 else { continue }
            let home = f.simdWorldTransform.inverse, size = simd_length(f.simdWorldTransform.columns.0)
            for part in parts {
                let t = home * part.node.simdWorldTransform
                for p in part.points {
                    let q = t * SIMD4(p, 1)
                    guard q.y > FlowerNode.Profile.minY, q.y < FlowerNode.Profile.maxY else { continue }
                    let widest = f.profile.at(q.y)
                    guard widest > 0 else { continue }
                    let gap = (simd_length(SIMD2(q.x, q.z)) - widest) * size
                    if gap < nearest { nearest = gap; at = "at height \(q.y), second \(i / 30)" }
                }
            }
        }
        #expect(f.bud.open == 1)
        #expect(nearest > 0.15, "\(nearest): \(at)")
    }

    /// Shut until the first petal falls, then never closing, and wide open while the last one is still falling.
    @Test func itOpensAsThePetalsFall() {
        let b = Self.scene("Petal By Petal"), length = 70.0, f = b.flower!
        b.setSongClock(position: 0, playing: true, duration: length)
        let n = f.petals.count, first = BloomScene.petalTime(0, of: n, length: length)
        var last: Float = 0, half: Float = 0
        for frame in 0..<Int(30 * (length - 2)) {
            b.frame(dt: 1 / 30)
            let t = Double(frame) / 30
            if t < first - 0.1 { #expect(f.bud.open == 0) }
            #expect(f.bud.open >= last)
            last = f.bud.open
            if frame == Int(30 * (first + length) / 2) { half = last }
        }
        #expect(half > 0.3 && half < 0.75, "halfway: \(half)")
        #expect(f.bud.open == 1, "still \(f.bud.open) two seconds before the end")
        let allDown = f.petals.allSatisfy(\.shed)
        #expect(allDown)
    }

    /// Back to the start of the song: it closes again. A new cover's colours change nothing about it.
    @Test func itFollowsTheSongBackAndKeepsItsPlace() {
        let b = Self.scene("Again")
        b.setSongClock(position: 150, playing: true, duration: 180)
        for _ in 0..<(30 * 8) { b.frame(dt: 1 / 30) }
        let open = b.flower!.bud.open
        #expect(open > 0.7)
        let before = b.flower!
        b.showAsync(genome: FlowerGenome.from(title: "Again"), palette: Palette.fallback(seed: 4), regrow: false)
        for _ in 0..<200 where b.flower! === before { Thread.sleep(forTimeInterval: 0.02); b.frame(dt: 0.001) }
        #expect(b.flower! !== before)
        #expect(abs(b.flower!.bud.open - open) < 0.02)
        b.setSongClock(position: 0, playing: true, duration: 180)
        for _ in 0..<(30 * 6) { b.frame(dt: 1 / 30) }
        #expect(b.flower!.bud.open == 0)
    }

    /// Reshaping it must never cost a frame.
    @Test func reshapingIsQuick() {
        for kind in FlowerKind.allCases {
            let f = StemTests.flower(kind)
            f.bud.shape(0.5)
            let t = CFAbsoluteTimeGetCurrent()
            for i in 0..<50 { f.bud.shape(0.5 + Float(i) / 100) }
            let ms = (CFAbsoluteTimeGetCurrent() - t) * 1000 / 50
            #expect(ms < 4, "\(kind.rawValue): \(ms) ms")
        }
    }

    /// The stem never shines through the small flower's petals, yet whatever else passes behind it does.
    @Test func onlyTheGreenIsHiddenBehindIt() throws {
        let f = StemTests.flower(.rose), veil = f.bud.veil
        #expect(veil.geometry?.firstMaterial?.colorBufferWriteMask == [])
        #expect(f.bud.petalNode.renderingOrder < veil.renderingOrder)
        let green = f.childNodes.filter { $0.geometry != nil } + [f.bud.shootNode, f.bud.sepalNode]
        #expect(green.count == 4 && green.allSatisfy { $0.renderingOrder > veil.renderingOrder })
        let scene = Self.scene("Rose")
        for d in scene.dragons { d.enumerateHierarchy { n, _ in #expect(n.renderingOrder < veil.renderingOrder) } }
        for p in f.petals { #expect(p.hinge.renderingOrder < veil.renderingOrder) }
        let flames = scene.scene.rootNode.childNodes.filter { $0.name?.hasPrefix("flames") == true }
        #expect(flames.count == 3 && flames.allSatisfy { $0.renderingOrder > green[0].renderingOrder })
    }
}

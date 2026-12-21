import SceneKit
import AppKit
import simd

/// A flower written in the song title. Every petal, sepal, leaf and the stem is covered in tiny
/// rows of the title's words that follow the petal's outline, each word on its own small tile with
/// see-through gaps between words and rows, so the flower reads as a hollow, glowing shape.
/// Petals can fall one at a time and regrow all together.
public final class FlowerNode: SCNNode {
    final class Petal {
        let node: SCNNode        // placed round the flower
        let hinge: SCNNode       // opens and closes the petal at its base
        let spec: PetalSpec
        var shed = false
        init(node: SCNNode, hinge: SCNNode, spec: PetalSpec) { self.node = node; self.hinge = hinge; self.spec = spec }
    }

    let headPivot = SCNNode()      // tilts the bloom towards the camera
    let spinNode = SCNNode()       // turns slowly round the bloom's own axis
    private(set) var petals: [Petal] = []
    let genome: FlowerGenome
    let colors: FlowerColors
    let plan: FlowerPlan
    let words: SCNMaterial
    /// The stem's tube: the same words, drawn from outside only.
    let stemWords: SCNMaterial
    public var kind: FlowerKind { plan.kind }

    private var open: Float = 0     // 0 closed bud … 1 fully open
    private var regrow: Float = 1   // after all petals have fallen: 0 … 1 as the new set grows

    /// Height of one row of title text, in scene units: small, like the reference.
    static let lineHeight: Float = 0.021
    private static var k: Float { 1 / (lineHeight * Float(WordTexture.rows)) }

    public init(genome: FlowerGenome, colors: FlowerColors, words image: CGImage) {
        self.genome = genome
        self.colors = colors
        self.plan = FlowerPlan.make(genome)
        self.words = WordTexture.glowMaterial(image)
        self.stemWords = WordTexture.glowMaterial(image, solid: true)
        super.init()
        headPivot.simdEulerAngles = SIMD3(plan.headTilt, 0, 0)
        addChildNode(headPivot)
        headPivot.addChildNode(spinNode)
        buildPetals()
        buildCenter()
        buildSepals()
        buildStem()
        measure()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Petal geometry

    /// The surface of one petal over s (0 base … 1 rim) and a (−1 … 1 across), in the petal's frame.
    struct PetalSurface {
        let sp: PetalSpec
        private var mz: [Float] = [], my: [Float] = [], ang: [Float] = []
        private var arc: [Float] = []           // ∫ r(a) da, for even letter widths along each row
        private static let steps = 48

        init(_ sp: PetalSpec) {
            self.sp = sp
            let n = Self.steps
            mz = [Float](repeating: 0, count: n + 1); my = mz; ang = mz
            for i in 0...n {
                let t = Float(i) / Float(n)
                ang[i] = sp.tilt + sp.curl * t * t
                if i > 0 {
                    let am = (ang[i] + ang[i - 1]) / 2
                    mz[i] = mz[i - 1] + sin(am) / Float(n)
                    my[i] = my[i - 1] + cos(am) / Float(n)
                }
            }
            arc = [Float](repeating: 0, count: 2 * n + 1)
            for i in 1...(2 * n) {
                let a0 = Float(i - 1) / Float(n) - 1, a1 = Float(i) / Float(n) - 1
                arc[i] = arc[i - 1] + (radius(a0) + radius(a1)) / 2 * (a1 - a0) * sp.spread
            }
        }

        /// Outline: distance from the base to the edge, as a fraction of the length.
        func radius(_ a: Float) -> Float {
            var v = pow(max(1 - pow(abs(a), sp.q), 0), sp.p)
            if sp.notch > 0 { v *= 1 - sp.notch * exp(-(a * a) / 0.012) }
            v *= 1 + sp.ruffle * 0.35 * sin(a * sp.ruffleFreq + sp.phase)
            return v
        }

        private func midline(_ t: Float) -> (Float, Float, Float) {
            let x = min(max(t, 0), 1) * Float(Self.steps)
            let i = min(Int(x), Self.steps - 1), f = x - Float(i)
            return (mz[i] + (mz[i + 1] - mz[i]) * f, my[i] + (my[i + 1] - my[i]) * f, ang[i] + (ang[i + 1] - ang[i]) * f)
        }

        func arcLength(_ a: Float) -> Float {
            let n = Self.steps
            let x = (min(max(a, -1), 1) + 1) * Float(n)
            let i = min(Int(x), 2 * n - 1), f = x - Float(i)
            return arc[i] + (arc[i + 1] - arc[i]) * f - arc[n]
        }

        func point(_ s: Float, _ a: Float) -> SIMD3<Float> {
            let L = sp.length
            let al = a * sp.spread
            let r = radius(a)
            let px = s * r * L * sin(al)
            let py = s * r * L * cos(al)
            let (z0, y0, an) = midline(py / L)
            let nin = SIMD2<Float>(-cos(an), sin(an))           // (z, y): towards the inside of the cup
            let wave = sp.ruffle * L * 0.55 * sin(a * sp.ruffleFreq * 1.6 + sp.phase * 1.7)
                * pow(s, 2.5) * (0.35 + 0.65 * abs(a))
            let off = sp.cup * px * px / L + wave
            var p = SIMD3<Float>(px, y0 * L + nin.y * off, z0 * L + nin.x * off)
            if sp.wrap > 0 {
                // Wrap round the flower's axis (which sits at z = −baseRadius in this frame).
                let rz = max(p.z + sp.baseRadius, 0.02)
                let psi = min(max(px / rz, -2.6), 2.6)
                let wx = rz * sin(psi), wz = rz * cos(psi) - sp.baseRadius
                p.x += (wx - p.x) * sp.wrap
                p.z += (wz - p.z) * sp.wrap
            }
            return p
        }
    }

    /// Adds a petal-like surface (petals, sepals, leaves) with text rows following its outline.
    static func addSurface(_ mb: inout MeshBuilder, _ sp: PetalSpec, rows: Int = 20, cols: Int = 28,
                           uOffset: Float, vOffset: Float,
                           color: (Float, Float) -> SIMD4<Float>) {
        let surf = PetalSurface(sp)
        let k = Self.k, L = sp.length
        mb.surface(rows: rows, cols: cols, twoSided: false, thickness: 0, position: { u, v in
            surf.point(0.04 + 0.96 * u, v)
        }, color: { u, v in color(0.04 + 0.96 * u, v) }, uv: { u, v, _ in
            let s = 0.04 + 0.96 * u
            return SIMD2(s * L * surf.arcLength(v) * k + uOffset, -s * L * k + vOffset)
        })
    }

    // MARK: Petals

    private func buildPetals() {
        var rng = SplitMix64(seed: genome.seed ^ 0x9E7A1)
        let outer = colors.band.simd, heart = colors.inner.simd
        let white = SIMD3<Float>(1, 0.96, 0.98)
        for sp in plan.petals {
            let vary = rng.range(0.85, 1.12)
            let base = mixc(outer, heart, pow(sp.depth, 0.8))
            let seed = rng.range(0, 100)
            var mb = MeshBuilder()
            Self.addSurface(&mb, sp, uOffset: rng.range(0, 1), vOffset: rng.range(0, 1)) { s, a in
                var c = base * (0.32 + 0.68 * smoothstep(0, 0.8, s))
                // Bright, glowing rim — the petal's outline is what you read first.
                let rim = smoothstep(0.86, 1.0, s)
                c *= (1 - 0.35 * sp.depth) * vary
                c = mixc(c, mixc(base, white, 0.6) * 1.35, rim * 0.85)
                if sp.spots > 0, s < 0.62, s > 0.12, hash2(floor(s * 34), floor(a * 16), seed) > 0.84 { c *= 0.3 }
                return lin(c)
            }
            let node = SCNNode(), hinge = SCNNode()
            node.simdPosition = SIMD3(sin(sp.azimuth) * sp.baseRadius, sp.height, cos(sp.azimuth) * sp.baseRadius)
            node.simdEulerAngles.y = sp.azimuth
            hinge.geometry = mb.geometry(words)
            node.addChildNode(hinge)
            spinNode.addChildNode(node)
            petals.append(Petal(node: node, hinge: hinge, spec: sp))
        }
    }

    // MARK: Centre

    private func buildCenter() {
        var mb = MeshBuilder()
        let gold = SIMD3<Float>(1.0, 0.72, 0.22), k = Self.k, lh = Self.lineHeight
        func disc(radius R: Float, dome: Float, color: SIMD3<Float>, y: Float = 0) {
            mb.surface(rows: 14, cols: 40, twoSided: false, thickness: 0, position: { u, v in
                let th = v * .pi, r = u * R
                return SIMD3(r * sin(th), y + dome * R * (1 - u * u), r * cos(th))
            }, color: { u, v in
                let seeds = hash2(floor(u * 9), floor(v * 14), 3) > 0.7 ? 0.45 : 1.0
                return lin(color * (0.5 + 0.7 * u) * Float(seeds))
            }, uv: { u, v, _ in SIMD2(u * R * v * .pi * k, -u * R * k) })
        }
        func stamens(count: Int, length: Float, ring: Float, color: SIMD3<Float>, tip: SIMD3<Float>, lean: Float) {
            for i in 0..<count {
                let az = Float(i) * 2.399963
                let r0 = ring * (0.4 + 0.6 * Float(i % 3) / 2)
                let len = length * (0.8 + 0.4 * hash2(Float(i), 1, 7))
                let path: [SIMD3<Float>] = (0...8).map { s in
                    let t = Float(s) / 8
                    let r = r0 + lean * len * t * t
                    return SIMD3(sin(az) * r, len * t, cos(az) * r)
                }
                mb.ribbon(path: path, normal: { _ in SIMD3(cos(az), 0, -sin(az)) },
                          width: { t in lh * (0.9 + 1.8 * smoothstep(0.78, 1, t)) },
                          color: { t in lin(mixc(color, tip, smoothstep(0.7, 1, t)) * (0.6 + 0.6 * t)) },
                          row: i % 40, alongOffset: hash2(Float(i), 2, 9))
            }
        }
        switch plan.center {
        case .none: break
        case let .stamens(count, length, discR, dark):
            let c = dark ? SIMD3<Float>(0.16, 0.08, 0.2) : gold
            disc(radius: discR, dome: 0.5, color: dark ? c : SIMD3(0.65, 0.75, 0.3))
            stamens(count: count, length: length, ring: discR, color: dark ? c * 1.6 : gold * 0.8,
                    tip: dark ? SIMD3(0.35, 0.2, 0.45) : SIMD3(1, 0.85, 0.4), lean: 0.6)
        case let .pod(R):
            disc(radius: R, dome: 0.18, color: SIMD3(0.75, 0.85, 0.35), y: 0.05)
            stamens(count: 36, length: 0.09, ring: R * 1.05, color: gold * 0.85, tip: SIMD3(1, 0.85, 0.45), lean: 0.9)
        case let .disc(R, dome, green):
            disc(radius: R, dome: dome, color: green ? SIMD3(0.45, 0.8, 0.4) : gold)
        case .lilyStamens:
            for i in 0..<6 {
                let az = Float(i) / 6 * 2 * .pi + 0.3
                let path: [SIMD3<Float>] = (0...14).map { s in
                    let t = Float(s) / 14
                    return SIMD3(sin(az) * 0.16 * t * t, 0.45 * t, cos(az) * 0.16 * t * t)
                }
                mb.ribbon(path: path, normal: { _ in SIMD3(cos(az), 0, -sin(az)) },
                          width: { t in lh * (1 + 2.6 * smoothstep(0.86, 1, t)) },
                          color: { t in lin(t > 0.86 ? SIMD3(0.75, 0.25, 0.1) : SIMD3(0.75, 0.85, 0.55)) },
                          row: i * 5)
            }
            let pistil: [SIMD3<Float>] = (0...14).map { s in SIMD3(0, 0.52 * Float(s) / 14, 0.02 * Float(s) / 14) }
            mb.ribbon(path: pistil, normal: { _ in SIMD3(1, 0, 0) },
                      width: { t in lh * (1.2 + 1.5 * smoothstep(0.9, 1, t)) },
                      color: { _ in lin(SIMD3(0.7, 0.85, 0.5)) }, row: 33)
        }
        guard !mb.pos.isEmpty else { return }
        spinNode.addChildNode(SCNNode(geometry: mb.geometry(words)))
    }

    // MARK: Sepals, stem and leaves

    private var leafColor: SIMD3<Float> { SIMD3(0.22, 0.85, 0.5) }

    private func buildSepals() {
        var mb = MeshBuilder()
        var rng = SplitMix64(seed: genome.seed ^ 0x5E9A)
        let leaf = leafColor
        for i in 0..<plan.sepalCount {
            let sp = PetalSpec(baseRadius: 0.04, length: rng.range(0.26, 0.34), spread: 0.32, q: 1.1, p: 0.8,
                               tilt: 2.0, curl: 0.5, cup: 0.6)
            var one = MeshBuilder()
            Self.addSurface(&one, sp, rows: 10, cols: 10, uOffset: rng.range(0, 1), vOffset: rng.range(0, 1)) { s, _ in
                lin(leaf * (0.5 + 0.6 * s))
            }
            // Place it round the head by rotating its vertices.
            let az = Float(i) / Float(plan.sepalCount) * 2 * .pi + 0.4
            let rot = simd_quatf(angle: az, axis: SIMD3(0, 1, 0))
            let offset = SIMD3<Float>(sin(az) * 0.04, -0.03, cos(az) * 0.04)
            mb.append(one, transform: { rot.act($0) + offset }, rotate: { rot.act($0) })
        }
        headPivot.addChildNode(SCNNode(geometry: mb.geometry(words)))
    }

    /// A slender stem with a gentle S-curve, tapering up to a small swelling (the hip) under the sepals,
    /// leaves on short stalks spiralling round it, and a few thorns on roses and camellias.
    /// Mint green and written in the title like everything else.
    private func buildStem() {
        var rng = SplitMix64(seed: genome.seed ^ 0x57E4)
        let bend = plan.stemBend
        let mint = SIMD3<Float>(0.3, 0.95, 0.64)
        let n = 56
        let sway = rng.range(-0.06, 0.06)
        let path: [SIMD3<Float>] = (0...n).map { i in
            let t = Float(i) / Float(n)                                // 0 under the bloom … 1 at the bottom
            let x = bend * 0.5 * t * t + (0.06 + sway) * sin(t * 2.6) * t
            let z = -0.03 - 0.16 * t + 0.045 * sin(t * 3.4)
            return SIMD3(x, -0.05 - t * 3.25, z)
        }
        func radius(_ t: Float) -> Float {
            0.015 + 0.011 * t + 0.03 * exp(-pow(t / 0.022, 2))       // thin, thicker low down, a hip on top
        }
        var mb = MeshBuilder()
        let k = Self.k
        mb.tube(path: path, sides: 14, radius: radius,
                color: { t in lin(mint * (0.62 - 0.18 * t) * (t < 0.03 ? 1.25 : 1)) },
                alongScale: k, aroundRepeat: 0.16 / (Self.lineHeight * Float(WordTexture.rows)))

        // Thorns: short hooked spikes pointing down and out.
        if plan.kind == .rose || plan.kind == .camellia {
            for _ in 0..<7 {
                let t = rng.range(0.1, 0.92)
                let i = min(Int(t * Float(n)), n - 1)
                let at = path[i]
                let az = rng.range(0, 2 * .pi)
                let out = SIMD3<Float>(sin(az), 0, cos(az))
                let r0 = radius(t)
                let spike: [SIMD3<Float>] = (0...6).map { j in
                    let u = Float(j) / 6
                    return at + out * (r0 * 0.6 + 0.05 * u) + SIMD3(0, 0.012 - 0.03 * u * u, 0)
                }
                mb.tube(path: spike, sides: 6, radius: { 0.009 * pow(1 - $0, 1.4) + 0.0008 },
                        color: { u in lin(mixc(mint * 0.6, SIMD3(0.95, 0.45, 0.4), u)) },
                        alongScale: k * 0.5, aroundRepeat: 0.05)
            }
        }

        // Leaves on short stalks, spiralling round the stem (each one turned ~137° from the last).
        let leaf = leafColor
        var az = rng.range(0, 2 * .pi)
        var leafNodes: [SCNNode] = []
        for i in 0..<plan.leafCount {
            let t = 0.24 + 0.17 * Float(i) + rng.range(-0.03, 0.03)
            let at = path[min(Int(t * Float(n)), n)]
            let dir = simd_normalize(SIMD3<Float>(sin(az), 0.42, cos(az)))
            let stalkEnd = at + dir * 0.13
            let stalk: [SIMD3<Float>] = (0...8).map { j in
                let u = Float(j) / 8
                return at + (stalkEnd - at) * u + SIMD3(0, 0.025 * sin(u * .pi), 0)
            }
            mb.tube(path: stalk, sides: 8, radius: { 0.009 - 0.003 * $0 },
                    color: { _ in lin(mint * 0.55) }, alongScale: k, aroundRepeat: 0.06)
            // A rose has compound leaves: a big leaflet at the end and a pair beside it.
            let leaflets: [(Float, Float, Float)] = plan.kind == .rose
                ? [(0, 1, 0), (-0.75, 0.62, 0.55), (0.75, 0.62, 0.55)]
                : [(0, 1, 0)]
            for (turn, scale, back) in leaflets {
                let sp = PetalSpec(length: (0.66 - 0.06 * Float(i)) * scale, spread: 0.48, q: 1.5, p: 0.72,
                                   ruffle: 0.018, ruffleFreq: 70, tilt: 1.12 + 0.1 * abs(turn), curl: 0.38, cup: 0.42)
                var lm = MeshBuilder()
                Self.addSurface(&lm, sp, rows: 22, cols: 18, uOffset: rng.range(0, 1), vOffset: rng.range(0, 1)) { s, a in
                    let mid = 1 - smoothstep(0.025, 0.08, abs(a))                      // midrib
                    let side = 1 - smoothstep(0.0, 0.09, abs(simd_fract(s * 7 - abs(a) * 2.4) - 0.5) * 2 - 0.82)
                    let vein = max(mid, side * 0.55 * smoothstep(0.1, 0.25, s))
                    var c = mixc(leaf * (0.4 + 0.6 * s), leaf * 1.5, vein * 0.65)
                    c = mixc(c, leaf * 1.6, smoothstep(0.9, 1.0, s) * 0.6)              // bright edge
                    return lin(c)
                }
                let node = SCNNode(geometry: lm.geometry(words))
                node.simdPosition = turn == 0 ? stalkEnd : at + (stalkEnd - at) * (1 - back * 0.6)
                node.simdEulerAngles = SIMD3(0, az + turn, rng.range(-0.15, 0.15))
                leafNodes.append(node)
            }
            az += 2.4
        }
        addChildNode(SCNNode(geometry: mb.geometry(stemWords)))
        leafNodes.forEach { addChildNode($0) }
    }

    // MARK: Shape, for the dragons and the launch animation

    /// How far the flower reaches from its own vertical axis at each height (flower-local units).
    struct Profile {
        static let minY: Float = -3.5, maxY: Float = 1.6, bins = 52
        var radius: [Float] = Array(repeating: 0, count: bins)
        var top: Float = 0
        static func bin(_ y: Float) -> Int { Int(((y - minY) / (maxY - minY) * Float(bins - 1)).rounded()) }
        func at(_ y: Float) -> Float {
            let f = (y - Self.minY) / (Self.maxY - Self.minY) * Float(Self.bins - 1)
            let i = Int(floor(f)), w = f - Float(i)
            let a = radius[min(max(i, 0), Self.bins - 1)], b = radius[min(max(i + 1, 0), Self.bins - 1)]
            return a + (b - a) * w
        }
    }
    private(set) var profile = Profile()
    /// The bloom as stacked rings (flower-local height and how far the petals reach there, round the
    /// flower's axis), from every vertex of the open flower: everything above the top of the stem.
    private(set) lazy var bloomRings: [(y: Float, r: Float)] = {
        let span = Profile.maxY - Profile.minY
        let rings = profile.radius.indices.compactMap { b -> (y: Float, r: Float)? in
            let y = Profile.minY + span * Float(b) / Float(Profile.bins - 1)
            return y > -0.55 && profile.radius[b] > 0.02 ? (y, profile.radius[b]) : nil
        }
        return rings.isEmpty ? [(0, 0.5)] : rings
    }()
    /// A sphere round the whole bloom (flower-local centre on the axis, and radius).
    private(set) lazy var bloomFrame: (centre: SIMD3<Float>, radius: Float) = {
        let ys = bloomRings.map(\.y)
        let cy = (ys.min()! + max(ys.max()!, profile.top)) / 2
        let r = bloomRings.map { sqrt($0.r * $0.r + ($0.y - cy) * ($0.y - cy)) }.max()!
        return (SIMD3(0, cy, 0), r)
    }()
    /// Points on the flower's surface with their colour (flower-local), where launch particles land.
    private(set) var cloud: [(p: SIMD3<Float>, c: SIMD3<Float>)] = []

    /// Read back every vertex of the open flower once, after it is built.
    private func measure() {
        var prof = Profile()
        var all: [(SIMD3<Float>, SIMD3<Float>)] = []
        var top: Float = -10
        func visit(_ node: SCNNode) {
            if let g = node.geometry,
               let vs = g.sources(for: .vertex).first, let cs = g.sources(for: .color).first {
                let m = node.simdConvertTransform(matrix_identity_float4x4, to: self)
                let count = vs.vectorCount
                vs.data.withUnsafeBytes { vb in
                    cs.data.withUnsafeBytes { cb in
                        for i in 0..<count {
                            let o = vs.dataOffset + i * vs.dataStride
                            let x = vb.load(fromByteOffset: o, as: Float.self)
                            let y = vb.load(fromByteOffset: o + 4, as: Float.self)
                            let z = vb.load(fromByteOffset: o + 8, as: Float.self)
                            let w = m * SIMD4<Float>(x, y, z, 1)
                            let p = SIMD3(w.x, w.y, w.z)
                            let b = Profile.bin(p.y)
                            if b >= 0 && b < Profile.bins {
                                prof.radius[b] = max(prof.radius[b], simd_length(SIMD2(p.x, p.z)))
                            }
                            top = max(top, p.y)
                            if i % 3 == 0 {
                                let co = cs.dataOffset + i * cs.dataStride
                                let c = SIMD3(cb.load(fromByteOffset: co, as: Float.self),
                                              cb.load(fromByteOffset: co + 4, as: Float.self),
                                              cb.load(fromByteOffset: co + 8, as: Float.self))
                                all.append((p, c))
                            }
                        }
                    }
                }
            }
            node.childNodes.forEach(visit)
        }
        visit(self)
        prof.top = top
        profile = prof
        // An even pick of surface points, at most ~1400.
        var rng = SplitMix64(seed: genome.seed ^ 0xC10D)
        let keep = min(1100, all.count)
        var picked: [(p: SIMD3<Float>, c: SIMD3<Float>)] = []
        picked.reserveCapacity(keep)
        for _ in 0..<keep { let (p, c) = all[Int(rng.next() % UInt64(all.count))]; picked.append((p, c)) }
        cloud = picked
    }

    /// Show the bloom fully open straight away (the launch animation builds it from particles instead).
    func openFully() { open = 1; regrow = 1 }

    /// Extra glow on the beat, the band of light sweeping up on each beat, and the launch reveal
    /// front (world heights).
    func setGlow(pulse: Float, reveal: Float, wave: Float = 0, waveY: Float = -100) {
        for m in [words, stemWords] {
            m.setValue(NSNumber(value: pulse), forKey: "pulse")
            m.setValue(NSNumber(value: reveal), forKey: "reveal")
            m.setValue(NSNumber(value: wave), forKey: "wave")
            m.setValue(NSNumber(value: waveY), forKey: "waveY")
        }
    }

    // MARK: Shedding

    public var allShed: Bool { !petals.isEmpty && petals.allSatisfy(\.shed) }

    /// Detach the outermost remaining petal; returns a copy in world space to let fall.
    func shedNext() -> SCNNode? {
        guard regrow >= 1, open > 0.95, let p = petals.first(where: { !$0.shed }) else { return nil }
        p.shed = true
        let copy = p.node.clone()
        copy.simdTransform = p.node.simdWorldTransform
        p.node.isHidden = true
        return copy
    }

    /// Same flower, new colours: carry over how open it is and which petals have fallen.
    func adoptState(from old: FlowerNode) {
        open = old.open
        regrow = old.regrow
        for (p, o) in zip(petals, old.petals) {
            p.shed = o.shed
            p.node.isHidden = o.shed
        }
    }

    /// Grow a whole new set of petals at once.
    func regrowAll() {
        for p in petals { p.shed = false; p.node.isHidden = false }
        regrow = 0
    }

    // MARK: Animation

    /// Smooth, music-independent motion: the bud opening, the slow turn, regrowth.
    func animate(time: Float, dt: Float, spin: Float) {
        spinNode.simdEulerAngles.y = spin
        open = min(open + dt / 3.2, 1)
        regrow = min(regrow + dt / 2.4, 1)
        let grow = max(BloomScene.easeOutBack(regrow), 0.001)
        let opening = min(open, 0.25 + 0.75 * regrow)
        for p in petals where !p.shed {
            let f = p.spec.depth
            let o = smoothstep(f * 0.35, f * 0.35 + 0.65, opening)
            let closeBy = p.spec.tilt * 0.85 + max(p.spec.curl, 0) * 0.3
            let breathe = 0.012 * sin(time * 0.7 + p.spec.phase)
            p.hinge.simdEulerAngles.x = -(1 - BloomScene.easeOutCubic(o)) * closeBy + breathe
            p.node.simdScale = SIMD3(repeating: grow)
        }
    }
}

extension MeshBuilder {
    /// Appends another mesh, moving its points with `transform` and its normals with `rotate`.
    mutating func append(_ o: MeshBuilder, transform: (SIMD3<Float>) -> SIMD3<Float>, rotate: (SIMD3<Float>) -> SIMD3<Float>) {
        let base = vertexCount
        for i in 0..<(o.pos.count / 3) {
            let p = transform(SIMD3(o.pos[i * 3], o.pos[i * 3 + 1], o.pos[i * 3 + 2]))
            let n = rotate(SIMD3(o.nrm[i * 3], o.nrm[i * 3 + 1], o.nrm[i * 3 + 2]))
            pos += [p.x, p.y, p.z]; nrm += [n.x, n.y, n.z]
        }
        col += o.col; tex += o.tex
        idx += o.idx.map { $0 + base }
    }
}

/// SceneKit reads vertex colours as linear light; our colours are sRGB, so convert them.
@inline(__always) func lin(_ c: SIMD3<Float>) -> SIMD4<Float> {
    let x = simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 4))
    return SIMD4(pow(x.x, 2.2), pow(x.y, 2.2), pow(x.z, 2.2), 1)
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}

import SceneKit
import AppKit
import simd

/// A flower written in the song title. Every petal, sepal, leaf and the stem is covered in tiny
/// rows of the title's words that follow its outline, with see-through gaps between words and rows, so
/// the flower reads as a hollow, glowing shape. (The stem and its leaves are in FlowerStem.swift.)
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
    let crowd: Float
    /// The stem's tube: the same words, drawn from outside only.
    let stemWords: SCNMaterial
    /// The leaves': as the petals', lit on their own.
    let leafWords: SCNMaterial
    public var kind: FlowerKind { plan.kind }
    /// The line the stem follows, from the bloom to the ground.
    var stemLine: StemLine?
    /// The bud beside the flower, which opens through the song.
    var bud: LittleBloom!

    private var open: Float = 0     // 0 closed bud … 1 fully open
    private var regrow: Float = 1   // after all petals have fallen: 0 … 1 as the new set grows

    /// Height of one row of title text, in scene units: small, like the reference.
    static let lineHeight: Float = 0.021
    private static var k: Float { 1 / (lineHeight * Float(WordTexture.rows)) }

    public init(genome: FlowerGenome, colors: FlowerColors, words image: CGImage) {
        self.genome = genome
        self.colors = colors
        self.plan = FlowerPlan.make(genome)
        self.crowd = Self.crowd(plan)
        self.words = WordTexture.glowMaterial(image, gain: 5.2, hot: 1.6, rim: -0.8)
        self.stemWords = WordTexture.glowMaterial(image, solid: true)
        stemWords.setValue(NSNumber(value: Float(1)), forKey: "tube")
        self.leafWords = WordTexture.independent(words)
        leafWords.setValue(NSNumber(value: Float(0)), forKey: "rim")
        leafWords.setValue(NSNumber(value: Float(3.7)), forKey: "gain")
        super.init()
        words.setValue(NSNumber(value: Self.gain(plan.petals, plan.kind)), forKey: "gain")
        headPivot.simdOrientation = Self.headTurn(plan)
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

        /// `angle`: which way it runs (from the flower's axis) at each point from base to tip, if not as `sp` says.
        init(_ sp: PetalSpec, angle: ((Float) -> Float)? = nil) {
            self.sp = sp
            let n = Self.steps
            mz = [Float](repeating: 0, count: n + 1); my = mz; ang = mz
            for i in 0...n {
                let t = Float(i) / Float(n)
                ang[i] = angle?(t) ?? sp.tilt + sp.curl * t * t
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

        /// How far apart the rows of words lie there: 1 along the top of the petal, less and less where
        /// they turn down along its sides and run together.
        func rowGap(_ a: Float) -> Float {
            let r = radius(a), e: Float = 0.01
            guard r > 0.001 else { return 0 }
            let slope = (radius(min(a + e, 1)) - radius(max(a - e, -1))) / (min(a + e, 1) - max(a - e, -1))
            let lean = slope / (r * sp.spread)
            return r / sqrt(1 + lean * lean)
        }

        /// How much of their light the words keep there: along the sides, where the rows all run together
        /// into the base, they fade out instead of being squeezed into long bright streaks.
        func keep(_ a: Float) -> Float { smoothstep(0.14, 0.4, rowGap(a)) }

        /// How much of a full round petal's light this one gives (a slender one has far less to give).
        var light: Float {
            (0..<24).reduce(0) { sum, i in
                let a = (Float(i) + 0.5) / 12 - 1, r = radius(a)
                return sum + r * r * keep(a)
            } / 24 * sp.spread * sp.length * sp.length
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
        }, color: { u, v in
            var c = color(0.04 + 0.96 * u, v)
            c.w = surf.keep(v)
            return c
        }, uv: { u, v, _ in
            let s = 0.04 + 0.96 * u
            return SIMD2(s * L * surf.arcLength(v) * k + uOffset, -s * L * k + vOffset)
        })
    }

    // MARK: Petals

    /// A petal's colour, made light enough to glow: as bright as its hue can be, and the blues, which hardly
    /// shine to the eye even then, a touch paler and (where they don't pile up in a crowd) brighter still.
    /// The hue stays the album's.
    static func lifted(_ c: SIMD3<Float>, crowd: Float = 0) -> SIMD3<Float> {
        let top = max(c.max(), 0.01), vivid = c / top * max(top, 0.92)
        let blue = max(vivid.z - max(vivid.x, vivid.y), 0)
        return mixc(vivid, SIMD3(0.75, 0.9, 1), min(blue * 0.45, 0.24)) * (1 + 0.3 * blue * (1 - crowd))
    }

    /// How much of its light a colour keeps in a crowded bloom: yellows, greens and pale blues look far
    /// brighter than reds and violets, and would burn out to white where petals overlap.
    static func even(_ c: SIMD3<Float>) -> Float {
        min(pow(0.42 / max(simd_dot(c, SIMD3(0.3, 0.59, 0.11)), 0.01), 0.8), 1)
    }

    /// How crowded a bloom is: 0 for an open one, whose petals hardly overlap … 1 for one that is all layers
    /// (a rose). Petals behind petals add up their light, so in a crowd each gives a little less, and
    /// the ones behind less still.
    static func crowd(_ plan: FlowerPlan) -> Float { crowd(plan.petals) }
    static func crowd(_ petals: [PetalSpec]) -> Float { smoothstep(0.5, 2.6, layers(petals)) }
    /// How brightly the petals' words shine: less in a crowded bloom, less still in a packed one (a
    /// ranunculus, a peony). An anemone's dozen broad petals leave no white-hot heart, so it can take more.
    static func gain(_ petals: [PetalSpec], _ kind: FlowerKind) -> Float {
        (8.3 - 2.45 * crowd(petals) - 1.9 * smoothstep(6.5, 12, layers(petals))) * (kind == .anemone ? 1.28 : 1)
    }
    /// How brightly the petals' rims shine: brightest where layer lies on layer, for them to be told apart,
    /// but not in a packed bloom, which has so many rims that they would run together into white.
    static func rims(_ petals: [PetalSpec]) -> Float { 1.35 + crowd(petals) * (0.8 - 0.2 * smoothstep(4, 7, layers(petals))) }
    /// How many full round petals' worth of light lie over one another in the bloom, on average.
    static func layers(_ petals: [PetalSpec]) -> Float {
        let reach = petals.map(\.length).max() ?? 1
        return petals.reduce(0) { $0 + PetalSurface($1).light } / (.pi * reach * reach)
    }

    /// The colours of one petal: s from its base to its rim, a across it (−1 … 1). `shade` sets it a touch
    /// apart from the next one. A `small` one has fewer veins and spots.
    static func paint(_ sp: PetalSpec, _ colors: FlowerColors, crowd: Float, rims: Float, shade: Float, seed: Float,
                      small: Bool = false) -> (Float, Float) -> SIMD4<Float> {
        let outer = colors.band.simd, heart = colors.inner.simd, white = SIMD3<Float>(1, 0.96, 0.98)
        let base = lifted(mixc(outer, heart, pow(sp.depth, 0.8)), crowd: crowd)
        let vary = shade * (1 - max(crowd, 0.4) * (1 - even(base)))
        let glow = mixc(lifted(heart, crowd: crowd), white, 0.2) * 1.15
        let bright: Float = rims - (0.35 + 0.5 * crowd) * sp.depth
        // In a crowd the inner petals' rims lie close together, most of all from the side: as bright as the outer
        // ones they would run into one white patch, the pale ones first. Their words take some of that light instead.
        let calm = 1 - crowd * min(sp.depth * 1.6, 1) * (1 - 0.7 * even(base))
        let edge = mixc(base, white, 0.6 - 0.4 * sp.depth) * bright * calm
        let veins: Float = small ? 2 : 4, grain = small ? SIMD2<Float>(12, 6) : SIMD2(34, 16)
        return { s, a in
            var c = base * (0.5 + 0.5 * smoothstep(0, 0.75, s))
            // Light wells up from the heart (where petals don't pile up over it, and burn out into one solid
            // patch), and fine veins carry it out towards the rim.
            c = mixc(c, glow, 0.5 * (1 - crowd) * (1 - 0.7 * sp.depth) * exp(-pow(s / 0.24, 2)))
            let vein = max(exp(-pow(a / 0.05, 2)), 0.6 * pow(max(cos(a * veins * 2 * .pi), 0), 6))
            c *= 1 + 0.55 * vein * smoothstep(1.0, 0.3, 1.1 - s) * (1 - smoothstep(0.75, 0.98, s))
            // Bright, glowing rim — the petal's outline is what you read first, most of all in a crowd.
            let rim = smoothstep(0.86, 1.0, s)
            c *= (1 - (0.45 + 0.35 * crowd) * sp.depth) * vary
            c = mixc(c, edge, rim * (0.9 - 0.4 * sp.depth))
            if sp.spots > 0, s < 0.62, s > 0.12, hash2(floor(s * grain.x), floor(a * grain.y), seed) > 0.84 { c *= 0.3 }
            return lin(c)
        }
    }

    private func buildPetals() {
        var rng = SplitMix64(seed: genome.seed ^ 0x9E7A1)
        let rims = Self.rims(plan.petals)
        for sp in plan.petals {
            let color = Self.paint(sp, colors, crowd: crowd, rims: rims, shade: rng.range(0.85, 1.12), seed: rng.range(0, 100))
            var mb = MeshBuilder()
            Self.addSurface(&mb, sp, cols: 36, uOffset: rng.range(0, 1), vOffset: rng.range(0, 1), color: color)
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
        Self.centre(plan.center, into: &mb)
        guard !mb.pos.isEmpty else { return }
        spinNode.addChildNode(SCNNode(geometry: mb.geometry(words)))
    }

    /// The heart of a flower. A small one has fewer, finer stamens, but words as big as the big one's.
    static func centre(_ kind: CenterKind, scale: Float = 1, into mb: inout MeshBuilder) {
        let few = scale < 1, fine: Float = few ? 0.62 : 1
        let gold = SIMD3<Float>(1.0, 0.72, 0.22), k = Self.k, lh = Self.lineHeight * fine
        func disc(radius R: Float, dome: Float, color: SIMD3<Float>, y: Float = 0) {
            mb.surface(rows: few ? 5 : 14, cols: few ? 18 : 40, twoSided: false, thickness: 0, position: { u, v in
                let th = v * .pi, r = u * R
                return SIMD3(r * sin(th), y + dome * R * (1 - u * u), r * cos(th))
            }, color: { u, v in
                let seeds = hash2(floor(u * 9), floor(v * 14), 3) > 0.7 ? 0.45 : 1.0
                return lin(color * (0.5 + 0.7 * u) * Float(seeds))
            }, uv: { u, v, _ in SIMD2(u * R * v * .pi * k, -u * R * k) })
        }
        func stamens(count: Int, length: Float, ring: Float, color: SIMD3<Float>, tip: SIMD3<Float>, lean: Float) {
            for i in 0..<(few ? count / 3 : count) {
                let az = Float(i) * 2.399963
                let r0 = ring * (0.4 + 0.6 * Float(i % 3) / 2)
                let len = length * (0.8 + 0.4 * hash2(Float(i), 1, 7))
                let path: [SIMD3<Float>] = (0...(few ? 4 : 8)).map { s in
                    let t = Float(s) / (few ? 4 : 8)
                    let r = r0 + lean * len * t * t
                    return SIMD3(sin(az) * r, len * t, cos(az) * r)
                }
                mb.ribbon(path: path, normal: { _ in SIMD3(cos(az), 0, -sin(az)) },
                          width: { t in lh * (0.9 + 1.8 * smoothstep(0.78, 1, t)) },
                          color: { t in lin(mixc(color, tip, smoothstep(0.7, 1, t)) * (0.6 + 0.6 * t)) },
                          row: i % 40, alongOffset: hash2(Float(i), 2, 9))
            }
        }
        switch kind {
        case .none: break
        case let .stamens(count, length, discR, dark):
            let c = dark ? SIMD3<Float>(0.16, 0.08, 0.2) : gold
            disc(radius: discR * scale, dome: 0.5, color: dark ? c : SIMD3(0.65, 0.75, 0.3))
            stamens(count: count, length: length * scale, ring: discR * scale, color: dark ? c * 1.6 : gold * 0.8,
                    tip: dark ? SIMD3(0.35, 0.2, 0.45) : SIMD3(1, 0.85, 0.4), lean: 0.6)
        case let .pod(R):
            disc(radius: R * scale, dome: 0.18, color: SIMD3(0.75, 0.85, 0.35), y: 0.05 * scale)
            stamens(count: 36, length: 0.09 * scale, ring: R * 1.05 * scale, color: gold * 0.85, tip: SIMD3(1, 0.85, 0.45), lean: 0.9)
        case let .disc(R, dome, green):
            disc(radius: R * scale, dome: dome, color: green ? SIMD3(0.45, 0.8, 0.4) : gold)
        case .lilyStamens:
            for i in 0..<6 {
                let az = Float(i) / 6 * 2 * .pi + 0.3
                let path: [SIMD3<Float>] = (0...14).map { s in
                    let t = Float(s) / 14
                    return SIMD3(sin(az) * 0.16 * t * t, 0.45 * t, cos(az) * 0.16 * t * t) * scale
                }
                mb.ribbon(path: path, normal: { _ in SIMD3(cos(az), 0, -sin(az)) },
                          width: { t in lh * (1 + 2.6 * smoothstep(0.86, 1, t)) },
                          color: { t in lin(t > 0.86 ? SIMD3(0.75, 0.25, 0.1) : SIMD3(0.75, 0.85, 0.55)) },
                          row: i * 5)
            }
            let pistil: [SIMD3<Float>] = (0...14).map { s in SIMD3(0, 0.52 * Float(s) / 14, 0.02 * Float(s) / 14) * scale }
            mb.ribbon(path: pistil, normal: { _ in SIMD3(1, 0, 0) },
                      width: { t in lh * (1.2 + 1.5 * smoothstep(0.9, 1, t)) },
                      color: { _ in lin(SIMD3(0.7, 0.85, 0.5)) }, row: 33)
        }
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
    /// The same for the bloom alone, without the stem and its leaves.
    private var bloomProfile = Profile()
    /// The bloom as stacked rings (flower-local height and how far the petals reach there, round the
    /// flower's axis), from every vertex of the open bloom down to a little below its base.
    private(set) lazy var bloomRings: [(y: Float, r: Float)] = {
        let span = Profile.maxY - Profile.minY
        let rings = profile.radius.indices.compactMap { b -> (y: Float, r: Float)? in
            let y = Profile.minY + span * Float(b) / Float(Profile.bins - 1)
            return y > -0.55 && bloomProfile.radius[b] > 0.02 ? (y, bloomProfile.radius[b]) : nil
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

    /// Read back every vertex of the open flower once, after it is built, and of its bud as it opens.
    private func measure() {
        var prof = Profile(), bloom = Profile()
        var all: [(SIMD3<Float>, SIMD3<Float>)] = []
        var top: Float = -10
        func visit(_ node: SCNNode, _ inBloom: Bool) {
            let inBloom = inBloom || node === headPivot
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
                                let r = simd_length(SIMD2(p.x, p.z))
                                prof.radius[b] = max(prof.radius[b], r)
                                if inBloom { bloom.radius[b] = max(bloom.radius[b], r) }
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
            node.childNodes.forEach { visit($0, inBloom) }
        }
        visit(self, false)
        // The dragons keep clear of the bud however far it has opened; everything else starts with it shut.
        let shut = all
        for step in 1...16 { bud.shape(Float(step) / 16); visit(bud, false) }
        bud.shape(0)
        all = shut
        prof.top = top
        profile = prof
        bloomProfile = bloom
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

    /// How much of the beat's lift the stem and leaves take. Green looks far brighter than any petal: at the
    /// petals' lift the words in it would drown on the beat.
    static let greenLift: Float = 0.72

    /// Extra glow on the beat, the band of light sweeping up on each beat, and the launch reveal
    /// front (world heights).
    func setGlow(pulse: Float, reveal: Float, wave: Float = 0, waveY: Float = -100) {
        for (m, lift) in [(words, Self.lift(crowd)), (stemWords, Self.greenLift), (leafWords, Self.greenLift)] {
            m.setValue(NSNumber(value: pulse * lift), forKey: "pulse")
            m.setValue(NSNumber(value: reveal), forKey: "reveal")
            m.setValue(NSNumber(value: m === words ? wave * (1 - 0.4 * crowd) : wave), forKey: "wave")
            m.setValue(NSNumber(value: waveY), forKey: "waveY")
        }
        bud.setGlow(pulse: pulse, reveal: reveal, wave: wave, waveY: waveY)
    }
    /// How much of the beat's lift the petals take.
    static func lift(_ crowd: Float) -> Float { 1.06 - 0.68 * crowd }

    /// Where the bloom is in `view` (the camera's world transform, inverted): its front petals stand out
    /// brighter from the ones behind.
    func setDepth(view: simd_float4x4) {
        let at = view * SIMD4(headPivot.simdWorldPosition, 1)
        let reach = (2.0 - 1.4 * crowd) * simd_length(headPivot.simdWorldTransform.columns.0)
        words.setValue(NSNumber(value: at.z), forKey: "midZ")
        words.setValue(NSNumber(value: reach), forKey: "deep")
        bud.setDepth(view: view)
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

    /// Same flower, new colours: carry over how open it and its bud are, and which petals have fallen.
    func adoptState(from old: FlowerNode) {
        bud.shape(old.bud.open)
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

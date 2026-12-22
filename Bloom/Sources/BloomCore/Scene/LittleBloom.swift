import SceneKit
import simd

/// The bud beside the flower. Through the song, as the big flower loses its petals, it opens into a small
/// flower of the same kind, written in the same words. Its petals unfold and grow the way real ones do: the
/// outer ones let go first and the heart comes last. Its shape is worked out afresh for every step of the
/// way, so nothing in it is ever stretched or squeezed.
final class LittleBloom: SCNNode {
    /// Where it grows: the line of its shoot when shut, and the way it leans out from the stem.
    struct Site { var foot: SIMD3<Float>, bend: SIMD3<Float>, tip: SIMD3<Float>, out: SIMD3<Float>, thin: Float }

    /// 0 a shut bud … 1 a flower.
    private(set) var open: Float = 0
    /// Where it has got to, between one step and the next.
    private var exact: Float = 0
    let shootNode = SCNNode(), sepalNode = SCNNode(), petalNode = SCNNode()
    /// Its petals again, unseen: they hide the stem and the leaves behind them, which would otherwise shine
    /// through between the words. Those are drawn after this, everything else before it, so a dragon or a big
    /// petal passing behind the small flower still shows through it, as through every other flower.
    let veil = SCNNode()
    private static let veilOrder = 1
    static let greenOrder = 2, fireOrder = 10
    private let unseen: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.colorBufferWriteMask = []
        m.isDoubleSided = true
        return m
    }()
    var site: Site

    private struct Petal {
        var spec: PetalSpec                    // when open
        var shut: PetalSpec                    // wrapped round the others
        var shutAngles: [Float]                // which way it runs when shut, from its base to its tip
        var order: Float                       // 0 opens first … 1 last
        var shell: Bool                        // seen on the outside of the bud; the others are still tiny inside
        var u: Float, line: Float              // where in the title its words begin, and with which line at its rim
    }
    static let rows = 9, cols = 18
    private let b: StemPlan.Bud
    private var petals: [Petal] = []
    var petalCount: Int { petals.count }
    /// How crowded the open flower is, and how brightly its words shine (as `FlowerNode` has it).
    private var crowd: Float = 0, gain: Float = 5
    private var heart = MeshBuilder()          // the small flower's centre
    private let green: SIMD3<Float>, blush: SIMD3<Float>
    private let seed: UInt64
    /// The words of its petals, lit on their own.
    let words: SCNMaterial
    private let leafWords: SCNMaterial, stemWords: SCNMaterial
    // The same at every step of its opening: only where things are changes.
    private var colours: SCNGeometrySource!, triangles: SCNGeometryElement!
    private var place: [SIMD3<Float>] = [], facing: [SIMD3<Float>] = [], text: [SIMD2<Float>] = []

    init(plan b: StemPlan.Bud, flower: FlowerPlan, colors: FlowerColors, green: SIMD3<Float>, blush: SIMD3<Float>,
         seed: UInt64, site: Site, words: SCNMaterial, stemWords: SCNMaterial, leafWords: SCNMaterial) {
        self.b = b
        self.green = green
        self.blush = blush
        self.seed = seed
        self.site = site
        self.words = WordTexture.independent(words)
        self.stemWords = stemWords
        self.leafWords = leafWords
        super.init()
        [shootNode, sepalNode, petalNode, veil].forEach(addChildNode)
        veil.renderingOrder = Self.veilOrder
        shootNode.renderingOrder = Self.greenOrder
        sepalNode.renderingOrder = Self.greenOrder
        makePetals(flower, colors)
        shape(0)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Its petals

    /// The shut bud's outline: round below, drawn out to a point.
    private func girth(_ u: Float) -> Float {
        let e = pow(min(max(u, 0), 1) + 0.03, 0.55) * pow(max(1 - u, 0), 0.62)
        return max(b.radius * e / 0.595, 0.004)
    }

    /// The line up the outside of the shut bud, `share` of its size: how long it is, and which way it runs
    /// (as an angle from the axis) at even steps along it.
    private func upTheSide(_ share: Float) -> (length: Float, angles: [Float]) {
        let n = 60
        let line = (0...n).map { SIMD2(girth(Float($0) / Float(n)) * share, b.length * share * Float($0) / Float(n)) }
        var arc: [Float] = [0]
        for i in 1...n { arc.append(arc[i - 1] + simd_distance(line[i], line[i - 1])) }
        var j = 1
        let angles = (0...24).map { k -> Float in
            let want = arc[n] * (Float(k) + 0.5) / 25
            while j < n, arc[j] < want { j += 1 }
            let d = line[j] - line[j - 1]
            return atan2(d.x, d.y)
        }
        return (arc[n], angles)
    }

    private func makePetals(_ flower: FlowerPlan, _ colors: FlowerColors) {
        var rng = SplitMix64(seed: seed)
        // The big flower's petals, or an even pick of them where it has a great many.
        let all = flower.petals, want = b.petals
        let chosen = all.count <= want ? all : (0..<want).map { all[$0 * (all.count - 1) / (want - 1)] }
        let spiral = all.count > want
        // How many of them make the outside of the bud: more where they are slender.
        let shell = spiral ? (all[0].spread < 0.6 ? 8 : 3) : max(chosen.filter { $0.depth == 0 }.count, 3)
        let turn = rng.range(0, 2 * .pi)
        crowd = FlowerNode.crowd(chosen)
        let rims = FlowerNode.rims(chosen)
        gain = FlowerNode.gain(chosen, flower.kind) * (1 - 0.22 * crowd)      // its petals are closer together
        var mesh = MeshBuilder()
        for (i, big) in chosen.enumerated() {
            let order = Float(i) / Float(max(chosen.count - 1, 1))
            var s = big
            s.azimuth = turn + (spiral ? Float(i) * 2.399963 : big.azimuth)
            s.length *= b.size; s.baseRadius *= b.size; s.height *= b.size
            s.ruffleFreq *= 0.5                                    // small petals have fewer waves
            let within = i < shell ? 1 : 1 - 0.55 * order
            let side = upTheSide(within)
            var shut = s
            shut.length = side.length; shut.baseRadius = girth(0) * within; shut.height = 0
            shut.cup = 0; shut.ruffle = 0; shut.wrap = 1
            // Wide enough to lap over the next one.
            let lap = min(.pi / Float(shell) * 1.3 * b.radius * within / (0.55 * side.length), 0.94)
            shut.spread = min(asin(lap), s.spread)
            petals.append(Petal(spec: s, shut: shut, shutAngles: side.angles, order: order, shell: i < shell,
                                u: rng.range(0, 1), line: Float(Int(rng.range(0, 40)))))
            // Coloured as the big petals are.
            let color = FlowerNode.paint(s, colors, crowd: crowd, rims: rims, shade: rng.range(0.88, 1.12), seed: rng.range(0, 100), small: true)
            let whole = FlowerNode.PetalSurface(s)
            mesh.surface(rows: Self.rows, cols: Self.cols, twoSided: false, thickness: 0, position: { u, v in SIMD3(v, u, 0) }, color: { u, v in
                let a = Self.across(v)
                var c = color(0.04 + 0.96 * u, a)
                c.w = whole.keep(a)
                return c
            })
        }
        FlowerNode.centre(flower.center, scale: b.size, into: &heart)
        let first = mesh.vertexCount
        mesh.nrm += heart.nrm; mesh.col += heart.col; mesh.pos += heart.pos; mesh.tex += heart.tex
        mesh.idx += heart.idx.map { $0 + first }
        let g = mesh.geometry(words)
        colours = g.sources(for: .color)[0]
        triangles = g.elements[0]
        let count = Int(mesh.vertexCount)
        place = .init(repeating: .zero, count: count)
        facing = .init(repeating: SIMD3(0, 1, 0), count: count)
        text = (0..<count).map { SIMD2(mesh.tex[$0 * 2], mesh.tex[$0 * 2 + 1]) }
    }

    /// Closer together towards a petal's sides, where its outline turns most.
    private static func across(_ v: Float) -> Float { 0.5 * v + 0.5 * sin(v * .pi / 2) }

    // MARK: Its light

    /// It glows as the big flower does, and left alone at the end, it keeps a glow of its own between the beats.
    /// Shut, its petals are wrapped so tightly that each gives less.
    func setGlow(pulse: Float, reveal: Float, wave: Float, waveY: Float) {
        let alone = 0.3 * smoothstep(0.8, 1, open) * max(1 - pulse, 0) * (1 - 0.6 * crowd)
        let shine = Self.shutGain + (gain - Self.shutGain) * smoothstep(0.1, 0.7, open)
        for (key, value) in [("gain", shine), ("pulse", pulse * FlowerNode.lift(crowd) + alone), ("reveal", reveal), ("wave", wave * (1 - 0.4 * crowd)), ("waveY", waveY)] {
            words.setValue(NSNumber(value: value), forKey: key)
        }
    }
    private static let shutGain: Float = 3.3

    /// Its front petals stand out from the ones behind.
    func setDepth(view: simd_float4x4) {
        let middle = simdConvertPosition(site.tip + axis * (0.5 * b.length * (1 - 0.6 * open)), to: nil)
        let reach = (b.radius + ((2 - 1.4 * crowd) * b.size - b.radius) * open) * simd_length(simdWorldTransform.columns.0)
        words.setValue(NSNumber(value: (view * SIMD4(middle, 1)).z), forKey: "midZ")
        words.setValue(NSNumber(value: reach), forKey: "deep")
    }

    /// How brightly it shines and how it is lit, for the website's live copy of it (`WebExport`).
    var webLight: [String: Float] {
        ["crowd": crowd, "gain": gain, "shutGain": Self.shutGain, "lift": FlowerNode.lift(crowd), "size": b.size,
         "radius": b.radius, "length": b.length]
    }
    /// The way up through the middle of it.
    var webAxis: SIMD3<Float> { axis }

    // MARK: Opening

    /// Moves on towards how far it should be open: gently, wherever the song has jumped to. It is made anew
    /// only once it has moved enough to see (well under a point), a dozen times a second in a usual song.
    func open(towards want: Float, dt: Float) {
        guard want != open else { return }
        exact += (want - exact) * min(dt * 1.6, 1)
        if abs(want - exact) < 0.0015, want == 0 || want == 1 { shape(want) } else if abs(exact - open) > 0.0004 { shape(exact) }
    }

    /// The way it looks when shut and when open.
    private var shutAxis: SIMD3<Float> { simd_normalize(site.tip - site.bend) }
    private var openAxis: SIMD3<Float> { site.out * sin(b.nod) + SIMD3(0, cos(b.nod), 0) }
    private var axis: SIMD3<Float> { simd_normalize(mixv(shutAxis, openAxis, smoothstep(0, 1, open))) }

    /// How far a point is from the line through the middle of it.
    func distanceFromAxis(_ p: SIMD3<Float>) -> Float {
        let d = p - site.tip, a = axis
        return simd_length(d - a * simd_dot(d, a))
    }

    func shape(_ amount: Float) {
        open = min(max(amount, 0), 1)
        exact = open
        let axis = self.axis, tip = site.tip
        let side = simd_normalize(simd_cross(SIMD3(0, 1, 0), site.out))
        let front = simd_normalize(simd_cross(side, axis)), across = simd_cross(axis, front)
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { tip + across * p.x + axis * p.y + front * p.z }

        // The shoot nods over as the flower on it grows heavy.
        var g = Greenery(rng: SplitMix64(seed: seed ^ 0x5007), tint: green, blush: blush)
        let green = self.green, blush = self.blush, thin = site.thin
        let bend = tip - axis * simd_distance(tip, site.bend)
        let steps = simd_distance(tip, site.foot) < 1 ? 20 : 40
        let shoot: [SIMD3<Float>] = (0...steps).map { i in
            let u = Float(i) / Float(steps), v = 1 - u
            return site.foot * (v * v) + bend * (2 * v * u) + tip * (u * u)
        }
        let hip = 0.35 * b.radius * open
        g.stalk(shoot, radius: { thin * (0.85 + 0.9 * exp(-$0 / 0.1)) + hip * smoothstep(0.93, 1, $0) }, sides: 8, twist: 0, small: 0.7, from: side) {
            mixc(green, blush, 0.3 * $0)
        }
        shootNode.geometry = g.tubes.geometry(stemWords)

        // The small leaves that held it fold down out of the way.
        let let_go = smoothstep(0, 0.55, open)
        for i in 0..<b.sepals {
            let a = (Float(i) + g.rng.range(-0.1, 0.1)) / Float(b.sepals) * 2 * .pi, reach = g.rng.range(0.6, 0.8)
            let around = across * cos(a) + front * sin(a)
            func shut(_ u: Float) -> SIMD2<Float> {                 // up along the bud, letting go of it near the tip
                SIMD2(girth(reach * u) * smoothstep(-0.2, 0.25, u) + 0.004 + 0.045 * pow(u, 4), b.length * (reach * u - 0.04))
            }
            var at = shut(0), path = [tip + around * at.x + axis * at.y], first: Float = 0
            for j in 1...12 {
                let u = Float(j) / 12, d = shut(u) - shut(u - 1 / 12)
                let angle = atan2(d.x, d.y), to = angle + (1.6 + 0.5 * u - angle) * let_go
                if j == 1 { first = to }
                at += SIMD2(sin(to), cos(to)) * simd_length(d)
                path.append(tip + around * at.x + axis * at.y)
            }
            g.blade(path, face: around * cos(first) - axis * sin(first),
                    .init(width: 0.26 * b.radius + 0.008, base: 0.35, tip: 0.8, fold: -0.25, curl: 0, veins: 0, rib: false))
        }
        if b.sepals > 0 { sepalNode.geometry = g.blades.geometry(leafWords) }

        // The petals, the outermost first.
        let k = Greenery.k
        var n = 0
        for p in petals {
            let e = smoothstep(p.order * 0.4, p.order * 0.4 + 0.6, open)
            // Those inside the bud are too small to see until the others make room.
            let size: Float = p.shell ? 1 : smoothstep(p.order * 0.3 - 0.01, p.order * 0.3 + 0.4, open)
            var s = p.spec
            func mix(_ path: KeyPath<PetalSpec, Float>) -> Float { p.shut[keyPath: path] + (p.spec[keyPath: path] - p.shut[keyPath: path]) * e }
            s.length = max(mix(\.length) * size, 0.002)
            s.baseRadius = mix(\.baseRadius); s.height = mix(\.height); s.spread = mix(\.spread)
            s.cup = mix(\.cup); s.wrap = mix(\.wrap); s.ruffle = mix(\.ruffle)
            let surface = FlowerNode.PetalSurface(s) { t in
                let x = t * 24, i = min(Int(x), 23)
                let shut = p.shutAngles[i] + (p.shutAngles[i + 1] - p.shutAngles[i]) * (x - Float(i))
                return shut + (p.spec.tilt + p.spec.curl * t * t - shut) * e
            }
            // Shut, the petals wind round one another.
            let wind = 1.1 * (1 - e) / max(b.length, 0.01)
            let first = n
            for r in 0...Self.rows {
                let along = 0.04 + 0.96 * Float(r) / Float(Self.rows)
                for c in 0...Self.cols {
                    let a = Self.across(2 * Float(c) / Float(Self.cols) - 1)
                    var q = surface.point(along, a)
                    q.z += s.baseRadius
                    let turn = s.azimuth + wind * q.y, st = sin(turn), ct = cos(turn)
                    q = SIMD3(q.x * ct + q.z * st, q.y + s.height, q.z * ct - q.x * st)
                    place[n] = world(q)
                    // Counted from the rim, so that its edge is always one whole line of words.
                    text[n] = SIMD2(along * s.length * surface.arcLength(a) * k + p.u,
                                    (1 - along) * s.length * k + p.line / Float(WordTexture.rows))
                    n += 1
                }
            }
            // Which way each part of it faces, from its neighbours.
            let wide = Self.cols + 1
            for r in 0...Self.rows {
                for c in 0...Self.cols {
                    func at(_ r: Int, _ c: Int) -> SIMD3<Float> { place[first + r * wide + c] }
                    let up = at(min(r + 1, Self.rows), c) - at(max(r - 1, 0), c)
                    let over = at(r, min(c + 1, Self.cols)) - at(r, max(c - 1, 0))
                    let f = simd_cross(up, over), size = simd_length(f)
                    facing[first + r * wide + c] = size > 1e-10 ? f / size : axis
                }
            }
        }
        let grown = max(smoothstep(0.3, 0.9, open), 0.001)
        for i in 0..<heart.pos.count / 3 {
            place[n + i] = world(SIMD3(heart.pos[i * 3], heart.pos[i * 3 + 1], heart.pos[i * 3 + 2]) * grown)
            facing[n + i] = across * heart.nrm[i * 3] + axis * heart.nrm[i * 3 + 1] + front * heart.nrm[i * 3 + 2]
        }
        remesh()
    }

    private func remesh() {
        func source(_ v: [SIMD3<Float>], _ what: SCNGeometrySource.Semantic) -> SCNGeometrySource {
            SCNGeometrySource(data: v.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: what, vectorCount: v.count,
                              usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4,
                              dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
        }
        let at = source(place, .vertex)
        let uv = SCNGeometrySource(data: text.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .texcoord, vectorCount: text.count,
                                   usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4,
                                   dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
        let seen = SCNGeometry(sources: [at, source(facing, .normal), colours, uv], elements: [triangles])
        seen.materials = [words]
        petalNode.geometry = seen
        let hidden = SCNGeometry(sources: [at], elements: [triangles])
        hidden.materials = [unseen]
        veil.geometry = hidden
    }
}

@inline(__always) private func mixv(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

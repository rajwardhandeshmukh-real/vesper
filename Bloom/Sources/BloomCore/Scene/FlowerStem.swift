import SceneKit
import simd

/// What one kind of flower stands on.
struct StemPlan {
    enum Leaves {
        case rose          // five toothed leaflets along a stalk
        case peony         // long smooth fingers in threes
        case lotus         // round pads on stalks of their own
        case dahlia        // pairs, facing each other, of three broad leaflets
        case ranunculus    // parsley-like, cut into narrow lobes
        case anemone       // a feathery ruff under the bloom, more from the ground
        case lily          // many slim blades up the whole stem
        case camellia      // glossy ovals, one side then the other
        case cosmos        // fine threads, each one line of words
    }
    var leaves: Leaves
    var radius: Float              // just under the neck
    var swell: Float               // how much thicker it is at the ground
    var cup: Float                 // radius of the green cup that holds the petals
    var cupLength: Float
    var neck: Float                // how far down the stem still leans the way the bloom looks
    var blush: Float               // how much of the petals' colour runs down into it
    var thorns: Int = 0
    var tint: SIMD3<Float>         // this kind's green

    static func of(_ kind: FlowerKind) -> StemPlan {
        switch kind {
        case .rose:
            StemPlan(leaves: .rose, radius: 0.03, swell: 0.012, cup: 0.064, cupLength: 0.12, neck: 0.42, blush: 0.3,
                     thorns: 13, tint: SIMD3(0.26, 0.9, 0.56))
        case .peony:
            StemPlan(leaves: .peony, radius: 0.034, swell: 0.012, cup: 0.075, cupLength: 0.1, neck: 0.5, blush: 0.35,
                     tint: SIMD3(0.24, 0.88, 0.5))
        case .lotus:
            StemPlan(leaves: .lotus, radius: 0.036, swell: 0.008, cup: 0.07, cupLength: 0.16, neck: 0.6, blush: 0.45,
                     tint: SIMD3(0.3, 0.92, 0.66))
        case .dahlia:
            StemPlan(leaves: .dahlia, radius: 0.031, swell: 0.012, cup: 0.07, cupLength: 0.08, neck: 0.34, blush: 0.5,
                     tint: SIMD3(0.24, 0.86, 0.46))
        case .ranunculus:
            StemPlan(leaves: .ranunculus, radius: 0.025, swell: 0.01, cup: 0.05, cupLength: 0.08, neck: 0.46, blush: 0.15,
                     tint: SIMD3(0.4, 0.95, 0.5))
        case .anemone:
            StemPlan(leaves: .anemone, radius: 0.027, swell: 0.01, cup: 0.04, cupLength: 0.1, neck: 0.55, blush: 0.5,
                     tint: SIMD3(0.36, 0.92, 0.54))
        case .lily:
            StemPlan(leaves: .lily, radius: 0.032, swell: 0.012, cup: 0.05, cupLength: 0.2, neck: 0.36, blush: 0.75,
                     tint: SIMD3(0.34, 0.95, 0.46))
        case .camellia:
            StemPlan(leaves: .camellia, radius: 0.031, swell: 0.016, cup: 0.066, cupLength: 0.09, neck: 0.36, blush: 0.15,
                     tint: SIMD3(0.18, 0.84, 0.52))
        case .cosmos:
            StemPlan(leaves: .cosmos, radius: 0.022, swell: 0.008, cup: 0.055, cupLength: 0.07, neck: 0.5, blush: 0.3,
                     tint: SIMD3(0.42, 0.95, 0.52))
        }
    }
}

/// The line the stem follows: it leaves the bloom the way the bloom leans, so the neck bends into it,
/// and comes down in a slow curve that turns a little at every leaf.
struct StemLine {
    static let length: Float = 3.45
    private static let steps = 230
    private var points: [SIMD3<Float>] = []
    private var ups: [SIMD3<Float>] = []

    /// `tilt`: how far the bloom nods to the viewer; `lean`: how far it leans to one side;
    /// `nodes`: where leaves grow (distance down the stem) and which way round they point.
    init(tilt: Float, lean: Float, neck: Float, nodes: [(at: Float, az: Float)]) {
        let ds = Self.length / Float(Self.steps)
        var p = SIMD3<Float>.zero
        for i in 0...Self.steps {
            let s = Float(i) * ds
            var side = lean * cos(.pi * 1.2 * s / Self.length)
            var nod = tilt * exp(-pow(s / neck, 1.5)) + 0.08 * sin(s * 1.9) * smoothstep(0.3, 1, s)
            // Stems step away from each leaf they grow.
            for n in nodes {
                let step = 0.05 * (smoothstep(n.at - 0.08, n.at + 0.08, s) - smoothstep(n.at + 0.1, n.at + 0.62, s))
                side += sin(n.az) * step
                nod += cos(n.az) * step
            }
            let up = simd_normalize(SIMD3(tan(side), 1, tan(nod)))
            if i > 0 { p -= simd_normalize(up + ups[i - 1]) * ds }
            points.append(p); ups.append(up)
        }
    }

    private func at(_ s: Float, _ list: [SIMD3<Float>]) -> SIMD3<Float> {
        let x = min(max(s / Self.length, 0), 1) * Float(Self.steps)
        let i = min(Int(x), Self.steps - 1)
        return list[i] + (list[i + 1] - list[i]) * (x - Float(i))
    }
    func point(_ s: Float) -> SIMD3<Float> { at(s, points) }
    /// The way the stem grows there (towards the bloom).
    func up(_ s: Float) -> SIMD3<Float> { simd_normalize(at(s, ups)) }
    func path(from a: Float, to b: Float, steps: Int) -> [SIMD3<Float>] {
        (0...steps).map { point(a + (b - a) * Float($0) / Float(steps)) }
    }
}

/// Builds leaves and stalks out of the title's words, all into two meshes: closed tubes and open blades.
private struct Greenery {
    var tubes = MeshBuilder()
    var blades = MeshBuilder()
    var rng: SplitMix64
    let tint: SIMD3<Float>
    static let row = FlowerNode.lineHeight
    static let k = 1 / (FlowerNode.lineHeight * Float(WordTexture.rows))

    /// A round stalk. Its rows of words always close up with no seam, and wind slowly round it. `small`: how
    /// much smaller than usual the words are, so that a tiny part still looks solid.
    mutating func stalk(_ path: [SIMD3<Float>], radius: (Float) -> Float, sides: Int = 10, twist: Float = 0.9, small: Float = 1,
                        color: @escaping (Float) -> SIMD3<Float>) {
        let mean = (0...8).reduce(Float(0)) { $0 + radius(Float($1) / 8) } / 9
        let rows = max((2 * .pi * mean / (Self.row * small)).rounded(), 2)
        let around = Float(Int(rng.range(0, 40)))
        tubes.tube(path: path, sides: sides, radius: radius, color: { _ in .zero }, alongScale: Self.k / small,
                   aroundRepeat: rows / Float(WordTexture.rows), alongOffset: rng.range(0, 1),
                   aroundOffset: around / Float(WordTexture.rows), twist: twist * Self.k * 0.25,
                   shade: { s, _ in lin(color(s)) })
    }

    /// A line that sets off along `dir` and is pulled over by its own weight.
    static func arch(from p: SIMD3<Float>, _ dir: SIMD3<Float>, length: Float, droop: Float, steps: Int) -> [SIMD3<Float>] {
        var d = simd_normalize(dir), at = p, out = [p]
        for i in 0..<steps {
            let u = (Float(i) + 0.5) / Float(steps)
            d = simd_normalize(d + SIMD3(0, -1, 0) * droop * (0.4 + 1.2 * u) / Float(steps))
            at += d * length / Float(steps)
            out.append(at)
        }
        return out
    }

    /// The upper face of a leaf growing along `t`, rolled a little about its own midrib. Seen from the side a
    /// flat leaf is only a line; a rolled one shows its face from every side as the flower turns.
    static func face(_ t: SIMD3<Float>, roll: Float) -> SIMD3<Float> {
        let flat = SIMD3<Float>(0, 1, 0) - t * t.y
        let n = simd_length(flat) > 0.05 ? simd_normalize(flat) : simd_normalize(simd_cross(t, SIMD3(1, 0, 0)))
        return simd_quatf(angle: roll, axis: t).act(n)
    }
    mutating func roll(_ about: Float = 0.75) -> Float { (rng.unit() < 0.5 ? -1 : 1) * about * rng.range(0.85, 1.15) }

    struct Shape {
        var width: Float               // widest half-width
        var base: Float = 0.6          // how quickly it opens out at the stalk
        var tip: Float = 0.8           // 1 and more: a long point … 0.4 round
        var teeth: Int = 0
        var bite: Float = 0.14         // how deep the teeth are
        var fold: Float = 0.22         // the halves rise from the midrib by this angle
        var wave: Float = 0
        var rib = true                 // a line of words along the middle

        /// Half-width at u (0 stalk … 1 tip), as a share of the widest.
        func outline(_ u: Float) -> Float {
            guard u > 0, u < 1 else { return 0 }
            let peak = base / (base + tip)
            let most = pow(peak, base) * pow(1 - peak, tip)
            var w = pow(u, base) * pow(1 - u, tip) / most
            if teeth > 0 { w *= 1 - bite * (1 - simd_fract(u * Float(teeth))) * smoothstep(0.05, 0.2, u) }
            return w
        }
    }

    /// One leaf blade along a line: rows of words run along its edge from the stalk to the tip and meet at
    /// the midrib, so the outline is always one clean, bright line of words.
    mutating func blade(_ path: [SIMD3<Float>], face n0: SIMD3<Float>, _ sh: Shape, tone: Float = 1) {
        let n = path.count - 1
        guard n >= 2 else { return }
        var t: [SIMD3<Float>] = [], up: [SIMD3<Float>] = []
        var face = n0
        for i in 0...n {
            let d = simd_normalize(path[min(i + 1, n)] - path[max(i - 1, 0)])
            face = simd_normalize(face - d * simd_dot(face, d))
            t.append(d); up.append(face)
        }
        let slide = rng.range(0, 1), wavePhase = rng.range(0, 6.28), line = Float(Int(rng.range(0, 40))) / Float(WordTexture.rows)
        let across: [Float] = [0, 0.08, 0.5, 0.86, 1]
        let fc = cos(sh.fold), fs = sin(sh.fold)
        for half: Float in [1, -1] {
            let base = blades.vertexCount
            var edge: Float = 0, mid: Float = 0, last = path[0]
            for i in 0...n {
                let u = Float(i) / Float(n), w = sh.width * sh.outline(u)
                let side = simd_cross(up[i], t[i]) * half
                let rise = up[i]
                func at(_ a: Float) -> SIMD3<Float> {
                    path[i] + side * (a * w * fc) + rise * (a * w * fs + sh.wave * a * a * sin(u * 11 + wavePhase + half))
                }
                let e = at(1)
                if i > 0 { edge += simd_distance(e, last); mid += simd_distance(path[i], path[i - 1]) }
                last = e
                let normal = simd_normalize(rise * fc - side * fs)
                for a in across {
                    let x = (mid + (edge - mid) * a) * Greenery.k + slide
                    let y = half * w * (1 - a) * Greenery.k
                    let rim = smoothstep(0.55, 1, a), rib = 1 - smoothstep(0, 0.4, a)
                    var c = tint * (0.62 + 0.38 * u + 0.25 * rib) * tone
                    c = mixc(c, mixc(tint, SIMD3(0.9, 1, 0.85), 0.38) * 1.35 * tone, rim * 0.8)
                    blades.vertex(at(a), normal, lin(c), SIMD2(x, y + line))
                }
            }
            let m = UInt32(across.count)
            for i in 0..<UInt32(n) {
                for j in 0..<(m - 1) {
                    let a = base + i * m + j, b = a + 1, d = a + m, f = d + 1
                    blades.idx += half > 0 ? [a, d, b, b, d, f] : [a, b, d, b, f, d]
                }
            }
        }
        guard sh.rib else { return }
        let green = tint
        thread(zip(path, up).map { $0 + $1 * 0.004 }.dropLast(max(n / 8, 1)), face: up, width: Self.row * 0.95,
               color: { green * (1.15 - 0.3 * $0) * tone })
    }

    /// One line of the title's words along a path: midribs, and leaves as fine as threads.
    mutating func thread(_ path: [SIMD3<Float>], face: [SIMD3<Float>], width: Float, color: (Float) -> SIMD3<Float>) {
        guard path.count >= 2 else { return }
        blades.ribbon(path: path, normal: { -face[$0] }, width: { _ in width }, color: { lin(color($0)) },
                      row: Int(rng.range(0, 40)), alongOffset: rng.range(0, 1))
    }
}

extension FlowerNode {
    /// The petals' colour, for the blush where they meet the stem.
    private var blush: SIMD3<Float> { mixc(colors.band.simd, SIMD3(1, 0.9, 0.95), 0.15) }

    /// Which way the bloom leans, so that it carries on the stem's curve.
    static func lean(_ plan: FlowerPlan) -> Float {
        (plan.stemBend < 0 ? -1 : 1) * (0.12 + 0.32 * min(abs(plan.stemBend), 0.35))
    }
    static func headTurn(_ plan: FlowerPlan) -> simd_quatf {
        simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(SIMD3(tan(lean(plan)), 1, tan(plan.headTilt))))
    }

    /// Where leaves grow: distance down the stem, and which way round it. They follow each other round by
    /// the golden angle, as real ones do; those in pairs stand crosswise. About the first three are in the
    /// window; the others are for riding a dragon and for zooming.
    private static func nodes(_ form: StemPlan.Leaves, _ rng: inout SplitMix64) -> [(at: Float, az: Float)] {
        let (spots, turn): ([Float], Float) = switch form {
        case .rose: ([0.8, 1.2, 1.62, 2.1, 2.7], 2.399963)
        case .peony: ([0.88, 1.34, 1.84, 2.5], 2.399963)
        case .dahlia: ([0.9, 1.42, 1.95, 2.6], .pi / 2)
        case .ranunculus: ([0.76, 1.12, 1.52, 1.98, 2.6], 2.399963)
        case .camellia: ([0.66, 0.93, 1.22, 1.54, 1.9, 2.35, 2.85], 2.399963)
        case .cosmos: ([1.0, 1.42, 1.9, 2.5], .pi / 2)
        case .lotus, .anemone, .lily: ([], 0)
        }
        let first = rng.range(0, 2 * .pi)
        return spots.enumerated().map { (at: $1 + rng.range(-0.04, 0.04), az: first + turn * Float($0) + rng.range(-0.15, 0.15)) }
    }

    func buildStem() {
        var rng = SplitMix64(seed: genome.seed ^ 0x57E4)
        let sp = StemPlan.of(plan.kind)
        let lean = Self.lean(plan)
        let nodes = Self.nodes(sp.leaves, &rng)
        let pairs = sp.leaves == .dahlia || sp.leaves == .cosmos
        let line = StemLine(tilt: plan.headTilt, lean: lean, neck: sp.neck, nodes: pairs ? [] : nodes)
        stemLine = line
        var g = Greenery(rng: rng, tint: sp.tint)
        let tint = sp.tint, blush = self.blush, end = StemLine.length

        // The stem: thicker towards the ground, with a joint at every leaf.
        func radius(_ s: Float) -> Float {
            var r = sp.radius + sp.swell * smoothstep(0.2, end, s)
            for n in nodes { r += 0.007 * exp(-pow((s - n.at) / 0.035, 2)) }
            return r
        }
        func color(_ s: Float) -> SIMD3<Float> {
            let green = tint * (1 - 0.45 * smoothstep(1.7, end, s))
            return mixc(green, blush, sp.blush * (1 - smoothstep(0.02, 0.6, s)))
        }
        let top = sp.cupLength * 0.75
        g.stalk(line.path(from: top, to: end, steps: 150), radius: { radius(top + $0 * (end - top)) }, sides: 16) {
            color(top + $0 * (end - top))
        }
        // The cup that holds the petals: a hip that narrows into the neck.
        let cupEnd = sp.cupLength * 1.6
        g.stalk(line.path(from: 0, to: cupEnd, steps: 18), radius: { u in
            let s = u * cupEnd, r = radius(cupEnd)
            let swell = smoothstep(-0.25, 0.3, s / sp.cupLength) * (1 - smoothstep(0.35, 1.45, s / sp.cupLength))
            return r + (sp.cup - r) * swell
        }, sides: 20, twist: 0) { u in color(u * cupEnd) * 1.12 }

        for _ in 0..<sp.thorns {
            let s = g.rng.range(0.42, 2.9), az = g.rng.range(0, 2 * .pi)
            let up = line.up(s), out = simd_normalize(simd_cross(up, SIMD3(cos(az), 0, -sin(az))))
            let r = radius(s), size = g.rng.range(0.075, 0.11)
            // Broad where it grows, and hooked towards the ground.
            let hook: [SIMD3<Float>] = (0...9).map { j in
                let u = Float(j) / 9
                return line.point(s) + out * (r * 0.5 + size * u) + up * (0.02 - size * 0.7 * u * u)
            }
            g.stalk(hook, radius: { 0.026 * pow(1 - $0, 1.1) + 0.0012 }, sides: 8, twist: 0, small: 0.5) { u in
                mixc(tint, mixc(blush, SIMD3(1, 0.8, 0.65), 0.6) * 1.35, smoothstep(0.05, 0.55, u))
            }
        }

        switch sp.leaves {
        case .rose: for n in nodes { roseLeaf(&g, line, n, radius(n.at)) }
        case .peony: for n in nodes { peonyLeaf(&g, line, n, radius(n.at)) }
        case .lotus: lotusPads(&g, line)
        case .dahlia: for n in nodes { for half: Float in [0, .pi] { dahliaLeaf(&g, line, (n.at, n.az + half), radius(n.at)) } }
        case .ranunculus: for n in nodes { cutLeaf(&g, line, n, radius(n.at)) }
        case .anemone: anemoneLeaves(&g, line)
        case .lily: lilyLeaves(&g, line, radius)
        case .camellia: for n in nodes { camelliaLeaf(&g, line, n, radius(n.at)) }
        case .cosmos: for n in nodes { for half: Float in [0, .pi] { cosmosLeaf(&g, line, (n.at, n.az + half), radius(n.at)) } }
        }
        addChildNode(SCNNode(geometry: g.tubes.geometry(stemWords)))
        if !g.blades.pos.isEmpty { addChildNode(SCNNode(geometry: g.blades.geometry(words))) }
    }

    // MARK: Leaves

    /// Which way a leaf sets off: outwards, at `rise` from straight up.
    private func outward(_ az: Float, rise: Float) -> SIMD3<Float> {
        SIMD3(sin(az) * sin(rise), cos(rise), cos(az) * sin(rise))
    }

    /// A leaf's stalk, from inside the stem outwards: broad where it joins, so it grows out of the stem.
    private func leafStalk(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float, dir: SIMD3<Float>,
                           length: Float, droop: Float, thickness: Float = 0.013) -> (end: SIMD3<Float>, dir: SIMD3<Float>, path: [SIMD3<Float>]) {
        let up = line.up(n.at)
        // It leaves close along the stem and then swings out.
        let start = line.point(n.at)
        var path = [start]
        var at = start, d = simd_normalize(up * 0.8 + dir)
        let steps = 14
        for i in 0..<steps {
            let u = Float(i + 1) / Float(steps)
            d = simd_normalize(d + (dir - d) * 0.35 + SIMD3(0, -droop * u / Float(steps), 0))
            at += d * (length + r) / Float(steps)
            path.append(at)
        }
        let green = g.tint, blush = self.blush
        g.stalk(path, radius: { thickness * (0.75 + 1.3 * exp(-$0 / 0.12)) }, sides: 8, twist: 0) {
            mixc(green * 0.95, blush, 0.25 * (1 - smoothstep(0, 0.5, $0)))
        }
        return (at, d, path)
    }

    /// Leaflet growing from `p`, `angle` away from the stalk's own direction within the leaf's plane.
    private func leaflet(_ g: inout Greenery, _ p: SIMD3<Float>, along d: SIMD3<Float>, face: SIMD3<Float>, angle: Float,
                         length: Float, droop: Float, _ shape: Greenery.Shape, steps: Int = 16, tone: Float = 1) {
        let turned = simd_quatf(angle: angle, axis: face).act(d)
        let path = Greenery.arch(from: p, turned, length: length, droop: droop, steps: steps)
        g.blade(path, face: face, shape, tone: tone)
    }

    /// Five toothed leaflets: two pairs along the stalk and the largest at its end.
    private func roseLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let st = leafStalk(&g, line, n, r, dir: outward(n.az, rise: 0.95), length: 0.42, droop: 0.5)
        let face = Greenery.face(st.dir, roll: g.roll())
        func shape(_ w: Float) -> Greenery.Shape { .init(width: w, base: 0.62, tip: 0.72, teeth: 9, wave: 0.005) }
        leaflet(&g, st.end, along: st.dir, face: face, angle: 0, length: 0.36, droop: 0.6, shape(0.12), steps: 36)
        for (u, len, w): (Int, Float, Float) in [(10, 0.27, 0.092), (6, 0.21, 0.07)] {
            for s: Float in [1, -1] {
                leaflet(&g, st.path[u], along: st.dir, face: face, angle: s * g.rng.range(0.95, 1.15), length: len,
                        droop: 0.35, shape(w), steps: 36, tone: 0.92)
            }
        }
    }

    /// Long fingers in threes, dark and smooth.
    private func peonyLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let st = leafStalk(&g, line, n, r, dir: outward(n.az, rise: 0.85), length: 0.26, droop: 0.4, thickness: 0.013)
        let face = Greenery.face(st.dir, roll: g.roll())
        func fingers(_ p: SIMD3<Float>, _ d: SIMD3<Float>, _ size: Float) {
            for a: Float in [0, 0.62, -0.62] {
                let long = a == 0 ? size : size * 0.78
                leaflet(&g, p, along: d, face: face, angle: a + g.rng.range(-0.07, 0.07), length: long, droop: 0.6,
                        .init(width: 0.18 * long, base: 0.75, tip: 1, wave: 0.006), steps: 20)
            }
        }
        fingers(st.end, st.dir, 0.46)
        for s: Float in [1, -1] {
            let d = simd_quatf(angle: s * 0.95, axis: face).act(st.dir)
            let arm = Greenery.arch(from: st.path[9], d, length: 0.1, droop: 0.1, steps: 5)
            let green = g.tint
            g.stalk(arm, radius: { _ in 0.008 }, sides: 6, twist: 0) { _ in green * 0.9 }
            fingers(arm.last!, d, 0.33)
        }
    }

    /// Round pads, each on a stalk of its own that rises beside the flower. Each tips a different way, so
    /// from any side one shows its face.
    private func lotusPads(_ g: inout Greenery, _ line: StemLine) {
        let green = g.tint
        let first = g.rng.range(0, 2 * .pi)
        for (i, (s, off, R)) in ([(1.02, 0.5, 0.3), (1.42, 0.46, 0.25), (1.8, 0.5, 0.31), (2.4, 0.4, 0.24)] as [(Float, Float, Float)]).enumerated() {
            let az = first + Float(i) * 2.399963
            let out = SIMD3<Float>(sin(az), 0, cos(az)), beside = SIMD3<Float>(cos(az), 0, -sin(az))
            let at = line.point(s), centre = SIMD3(at.x, at.y, at.z) + out * off
            let axis = simd_normalize(SIMD3<Float>(0, 1, 0) + beside * (i % 2 == 0 ? 0.85 : -0.85) - out * 0.12)   // the pad's face
            let foot = line.point(StemLine.length) + out * 0.12
            // Up from the ground, then over into the middle of the pad from below.
            let path: [SIMD3<Float>] = (0...40).map { i in
                let u = Float(i) / 40, v = 1 - u
                let a = foot, b = foot + out * off * 0.6 + SIMD3(0, 1, 0), c = centre - axis * 0.42
                return a * (v * v * v) + b * (3 * v * v * u) + c * (3 * v * u * u) + centre * (u * u * u)
            }
            g.stalk(path, radius: { 0.021 - 0.005 * $0 }, sides: 10) { green * (0.6 + 0.4 * $0) }
            let x = simd_normalize(simd_cross(axis, out)), z = simd_cross(x, axis)
            let phase = g.rng.range(0, 6.28), slide = g.rng.range(0, 1)
            func edge(_ th: Float) -> Float { R * (1 + 0.025 * sin(th * 5 + phase) + 0.02 * sin(th * 8 + phase * 2)) }
            // Rings of words round the middle; the rows count from the rim, so it stays a clean line.
            let copies = (2 * .pi * R * 0.72 * Greenery.k).rounded(.up)
            let k = Greenery.k
            g.blades.surface(rows: 12, cols: 64, twoSided: false, thickness: 0, position: { u, v in
                let th = v * .pi, rr = edge(th) * (0.06 + 0.94 * u)
                let dish = 0.13 * R * (u * u) + 0.05 * R * u * u * sin(th * 5 + phase)
                return centre + x * (rr * cos(th)) + z * (rr * sin(th)) + axis * dish
            }, color: { u, v in
                let vein = pow(abs(cos(v * .pi * 9)), 14)                 // veins from the middle to the rim
                let rim = smoothstep(0.86, 1, u)
                let c = green * (0.45 + 0.35 * u + 0.45 * vein * (1 - 0.5 * u))
                return lin(mixc(c, mixc(green, SIMD3(0.9, 1, 0.85), 0.35) * 1.25, rim * 0.8))
            }, uv: { u, v, _ in SIMD2(-v * 0.5 * copies + slide, -R * (0.06 + 0.94 * u) * k) })
        }
    }

    /// Three broad leaflets; two such leaves face each other at every joint.
    private func dahliaLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let st = leafStalk(&g, line, n, r, dir: outward(n.az, rise: 0.9), length: 0.24, droop: 0.4, thickness: 0.012)
        let face = Greenery.face(st.dir, roll: g.roll())
        func shape(_ w: Float) -> Greenery.Shape { .init(width: w, base: 0.6, tip: 0.8, teeth: 7, bite: 0.18) }
        leaflet(&g, st.end, along: st.dir, face: face, angle: 0, length: 0.42, droop: 0.65, shape(0.13), steps: 28)
        for s: Float in [1, -1] {
            leaflet(&g, st.path[11], along: st.dir, face: face, angle: s * 0.95, length: 0.25, droop: 0.4, shape(0.078), steps: 28, tone: 0.92)
        }
    }

    /// Cut deep, like parsley.
    private func cutLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let st = leafStalk(&g, line, n, r, dir: outward(n.az, rise: 0.8), length: 0.2, droop: 0.35, thickness: 0.009)
        lobes(&g, st.end, st.dir, face: Greenery.face(st.dir, roll: g.roll()), reach: 0.34)
    }

    /// Three lobes spread like a hand, each with two smaller ones of its own.
    private func lobes(_ g: inout Greenery, _ p: SIMD3<Float>, _ d: SIMD3<Float>, face: SIMD3<Float>, reach: Float, spread: Float = 0.95) {
        for i in -1...1 {
            let long = reach * (i == 0 ? 1 : 0.8)
            let way = simd_quatf(angle: Float(i) * spread + g.rng.range(-0.06, 0.06), axis: face).act(d)
            let path = Greenery.arch(from: p, way, length: long, droop: 0.5, steps: 18)
            g.blade(path, face: face, .init(width: 0.17 * long, base: 0.95, tip: 0.7, fold: 0.15))
            for s: Float in [1, -1] {
                leaflet(&g, path[7], along: simd_normalize(path[8] - path[6]), face: face, angle: s * 0.72, length: long * 0.5,
                        droop: 0.3, .init(width: 0.085 * long, base: 0.8, tip: 0.7, fold: 0.15, rib: false), steps: 12)
            }
        }
    }

    /// A ruff of three cut leaves round the neck, and tall ones that rise from the ground.
    private func anemoneLeaves(_ g: inout Greenery, _ line: StemLine) {
        let s: Float = 0.7, up = line.up(s), p = line.point(s)
        let turn = g.rng.range(0, 1)
        for i in 0..<3 {
            let az = (Float(i) + turn) / 3 * 2 * .pi
            let d = simd_normalize(SIMD3<Float>(sin(az), 0, cos(az)) + up * 0.55)
            lobes(&g, p, d, face: Greenery.face(d, roll: g.roll(0.2)), reach: 0.36, spread: 0.7)
        }
        let green = g.tint, first = g.rng.range(0, 2 * .pi)
        for (i, (s, off)) in ([(1.3, 0.3), (1.6, 0.34), (1.95, 0.3), (2.4, 0.3)] as [(Float, Float)]).enumerated() {
            let az = first + Float(i) * 2.399963, out = SIMD3<Float>(sin(az), 0, cos(az))
            let foot = line.point(StemLine.length) + out * 0.08, end = line.point(s) + out * off
            let bend = SIMD3(foot.x, end.y - 0.15, foot.z) + out * off * 0.3
            let path: [SIMD3<Float>] = (0...30).map { i in
                let u = Float(i) / 30, v = 1 - u
                return foot * (v * v) + bend * (2 * v * u) + end * (u * u)
            }
            g.stalk(path, radius: { 0.014 - 0.004 * $0 }, sides: 8) { green * (0.6 + 0.4 * $0) }
            let d = simd_normalize(path[30] - path[28])
            lobes(&g, end, d, face: Greenery.face(d, roll: g.roll()), reach: 0.36)
        }
    }

    /// Slim blades in a spiral up the whole stem, shorter towards the bloom.
    private func lilyLeaves(_ g: inout Greenery, _ line: StemLine, _ radius: (Float) -> Float) {
        var az = g.rng.range(0, 2 * .pi)
        let count = 24
        for i in 0..<count {
            let f = Float(i) / Float(count - 1)
            let s = 0.5 + 2.45 * f + g.rng.range(-0.02, 0.02)
            let out = SIMD3<Float>(sin(az), 0, cos(az))
            let long = (0.32 + 0.3 * smoothstep(0, 0.45, f)) * g.rng.range(0.9, 1.1)
            let d = simd_normalize(out * 0.85 + line.up(s))
            let path = Greenery.arch(from: line.point(s) + out * radius(s) * 0.6, d, length: long, droop: 1.4, steps: 18)
            g.blade(path, face: Greenery.face(d, roll: g.roll(0.55)), .init(width: 0.056, base: 0.4, tip: 0.85, fold: 0.3, rib: false),
                    tone: 1 - 0.3 * smoothstep(0.55, 1, f))
            az += 2.399963
        }
    }

    /// Broad, glossy ovals on short stalks.
    private func camelliaLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let st = leafStalk(&g, line, n, r, dir: outward(n.az, rise: g.rng.range(0.85, 1.1)), length: 0.09, droop: 0.15, thickness: 0.012)
        leaflet(&g, st.end, along: st.dir, face: Greenery.face(st.dir, roll: g.roll()), angle: 0, length: g.rng.range(0.46, 0.54),
                droop: 0.65, .init(width: 0.148, base: 0.55, tip: 0.62, teeth: 14, bite: 0.06, wave: 0.005), steps: 42)
    }

    /// Threads that branch and branch again, each a single line of the title.
    private func cosmosLeaf(_ g: inout Greenery, _ line: StemLine, _ n: (at: Float, az: Float), _ r: Float) {
        let dir = outward(n.az, rise: g.rng.range(0.65, 0.85))
        let face = Greenery.face(dir, roll: g.roll())
        let main = Greenery.arch(from: line.point(n.at) + dir * r * 0.5, dir, length: 0.62, droop: 0.6, steps: 20)
        let green = g.tint
        func thread(_ path: [SIMD3<Float>], _ bright: Float) {
            g.thread(path, face: Array(repeating: face, count: path.count), width: FlowerNode.lineHeight * 0.9) { green * (0.75 + 0.45 * $0) * bright }
        }
        thread(main, 1)
        for (i, len): (Int, Float) in [(5, 0.27), (9, 0.27), (13, 0.2)] {
            let d = simd_normalize(main[i + 1] - main[i - 1])
            for s: Float in [1, -1] {
                let arm = Greenery.arch(from: main[i], simd_quatf(angle: s * 0.55, axis: face).act(d), length: len, droop: 0.4, steps: 10)
                thread(arm, 0.95)
                let twig = simd_quatf(angle: s * 0.5, axis: face).act(simd_normalize(arm[5] - arm[4]))
                thread(Greenery.arch(from: arm[4], twig, length: len * 0.55, droop: 0.25, steps: 6), 0.9)
            }
        }
    }

    // MARK: Sepals

    /// The small leaves that held the bud, under the petals. A lily has none, and an anemone has its ruff.
    func buildSepals() {
        // (how many, length, half-width, angle from the bloom's axis, how far they bend back)
        let (count, long, wide, open, back): (Int, Float, Float, Float, Float) = switch plan.kind {
        case .rose: (5, 0.36, 0.044, 1.75, 0.9)
        case .peony: (5, 0.28, 0.08, 1.5, 0.5)
        case .lotus: (4, 0.3, 0.075, 1.3, 0.5)
        case .dahlia: (8, 0.21, 0.034, 1.9, 0.8)
        case .ranunculus: (5, 0.24, 0.052, 1.65, 0.8)
        case .camellia: (6, 0.19, 0.075, 1.4, 0.3)
        case .cosmos: (8, 0.25, 0.03, 1.65, 0.4)
        case .anemone, .lily: (0, 0, 0, 0, 0)
        }
        guard count > 0 else { return }
        let sp = StemPlan.of(plan.kind)
        var g = Greenery(rng: SplitMix64(seed: genome.seed ^ 0x5E9A), tint: sp.tint)
        for i in 0..<count {
            let az = (Float(i) + g.rng.range(-0.1, 0.1)) / Float(count) * 2 * .pi + 0.4
            let d = outward(az, rise: open + g.rng.range(-0.12, 0.12))
            let from = SIMD3<Float>(sin(az), 0, cos(az)) * sp.cup * 0.7 + SIMD3(0, -0.03, 0)
            let path = Greenery.arch(from: from, d, length: long * g.rng.range(0.9, 1.1), droop: back, steps: 18)
            g.blade(path, face: Greenery.face(d, roll: g.roll(0.15)), .init(width: wide, base: 0.4, tip: 0.95, fold: 0.3, rib: wide > 0.05))
        }
        headPivot.addChildNode(SCNNode(geometry: g.blades.geometry(words)))
    }
}

import SceneKit
import AppKit
import simd

/// What a dragon is written in, made once per song from the title (shared by all three dragons).
struct DragonWords {
    let title: String
    let skin: SCNMaterial        // legs: green letters, hollow between the words
    let scales: SCNMaterial      // body and head: coloured by the mesh (dark back, emerald sides, gold belly, ember mouth)
    let gold: SCNMaterial        // horns, spikes, quills
    let fins: SCNMaterial        // the crest's blades and the tail: seen from both sides, coloured by the mesh
    let bone: SCNMaterial        // teeth
    let claw: SCNMaterial        // claws: darker, so that they don't outshine the body
    let eye: SCNMaterial
    let nostril: SCNMaterial
    let fireSheet: CGImage
    let fireFrames: Int

    var words: [SCNMaterial] { [skin, scales, gold, fins] }
    var all: [SCNMaterial] { [skin, scales, gold, fins, bone, claw, eye, nostril] }

    /// The same words with materials of its own, so one dragon can fade while the others don't.
    init(copying o: DragonWords) {
        title = o.title
        skin = WordTexture.independent(o.skin); scales = WordTexture.independent(o.scales)
        gold = WordTexture.independent(o.gold); fins = WordTexture.independent(o.fins)
        bone = WordTexture.independent(o.bone); claw = WordTexture.independent(o.claw); eye = WordTexture.independent(o.eye)
        nostril = WordTexture.independent(o.nostril)
        fireSheet = o.fireSheet; fireFrames = o.fireFrames
    }

    init(title: String) {
        self.title = title
        // The same glowing, hollow word tiles as the flower, lit green and gold.
        let img = WordTexture.glowWords(title: title, seed: FlowerGenome.fnv1a(title) ^ 0xD7A6)
        let goldTint = SIMD3<Float>(1.0, 0.5, 0.05)
        skin = WordTexture.glowMaterial(img, gain: 3.6, hot: 1.5, tint: DragonNode.flank, solid: true, rim: 0.9)
        scales = WordTexture.glowMaterial(img, gain: 3.8, hot: 1.5, solid: true, rim: 0.9)
        gold = WordTexture.glowMaterial(img, gain: 3.0, hot: 1.3, tint: goldTint, solid: true, rim: 0.5)
        for p in [gold.diffuse, gold.emission] { p.contentsTransform = SCNMatrix4MakeScale(2, 2, 1) }
        fins = WordTexture.glowMaterial(img, gain: 2.8, hot: 1.3)
        bone = WordTexture.glowSolid(SIMD3(1.0, 0.82, 0.55), gain: 1.2)
        claw = WordTexture.glowSolid(SIMD3(1.0, 0.56, 0.2), gain: 1.1)
        eye = WordTexture.glowSolid(SIMD3(1, 1, 1), gain: 1.8)
        nostril = WordTexture.glowSolid(SIMD3(1.0, 0.22, 0.03), gain: 1.6)
        (fireSheet, fireFrames) = Letters3D.sheet(title)
    }
}

/// A green wyrm hunting round the flower. Every scale, spike and horn is written in the title.
public final class DragonNode: SCNNode {
    static let segmentCount = 64
    /// Height of one line of title text on the body (small, so the dragon reads as a dragon).
    static let lineHeight: Float = 0.025
    static let headScale: Float = 1.3
    static let frontLegs = 12, hindLegs = 32

    let index: Int
    private var segments: [SCNNode] = []
    private let bodyNode = SCNNode()
    private let head = SCNNode()
    private let jaw = SCNNode()
    private let mouth = SCNNode()
    private(set) var headS: Float
    private let phase: Float
    private let size: Float
    private var words: DragonWords?
    /// Whether it has been given the title's words yet (it shows nothing until then).
    var hasWords: Bool { words != nil }
    /// How far out to keep from the flower, by height. Eased towards `targetClearance` each frame.
    var clearance = Clearance()
    var targetClearance = Clearance()
    /// Extra distance on big drops.
    var surgeOut: Float = 0
    /// Where the body has been: trail[0] is the head. The body is laid along it.
    private var trail: [SIMD3<Float>] = []
    /// The way up out of the back of its neck: the rest of the body takes its bearings from it.
    private var crown = SIMD3<Float>(0, 1, 0)
    /// The body's ripple, advanced a little every frame (its speed can change without the body jumping).
    private var ripple: Float = 0
    /// The dragon's own clock, for its slower sways: it goes round every 20π seconds, when they have all
    /// come back to where they began, so it stays as exact after a day of music as at the start.
    private var sway: Float = 0
    private static let swayRound: Float = 20 * .pi
    /// When it last eyed the flower (seconds ago).
    private var sinceLunge: Float
    /// Lights running down the body: how long ago each set off from the head, and how bright it is.
    private var runners: [(age: Float, light: Float)] = []
    private var skin: DragonSkin
    private var limbs: [(node: SCNNode, phase: Float)] = []
    /// 0 while flying in, rising to 1 once on the orbit, so the lunges ease in rather than snap.
    private var calm: Float = 1
    private var segLength: Float { 0.056 * size }
    /// Flying in from off screen: starts at `start`, lasts `duration`, from the point `from`.
    private var entry: (start: Float, duration: Float, from: SIMD3<Float>, offset: SIMD3<Float>?)?

    public init(index: Int) {
        self.index = index
        phase = Float(index) * 2.1
        headS = Float(index) / 3 * 2 * .pi
        size = [1.0, 0.86, 1.12][index % 3]
        sinceLunge = (Float(index) * 2.1 * 2.3).truncatingRemainder(dividingBy: Self.lungeEvery)
        skin = DragonSkin(segLength: 0.056 * size, shade: Self.bodyShade)
        super.init()
        addChildNode(bodyNode)
        for _ in 0..<Self.segmentCount {
            let seg = SCNNode()
            addChildNode(seg)
            segments.append(seg)
        }
        addChildNode(head)
        head.addChildNode(jaw)
        head.addChildNode(mouth)
        jaw.simdPosition = Self.hinge
        mouth.simdPosition = SIMD3(0, -0.02, 0.28)
        head.simdScale = SIMD3(repeating: Self.headScale)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Carry on swimming exactly where `other` was (used when a new song re-writes the dragons).
    func continueFrom(_ other: DragonNode) {
        headS = other.headS
        clearance = other.clearance
        targetClearance = other.targetClearance
        trail = other.trail
        crown = other.crown
        ripple = other.ripple
        sway = other.sway
        sinceLunge = other.sinceLunge
        runners = other.runners
        calm = other.calm
        entry = other.entry
        isHidden = other.isHidden
    }

    /// Its parts and swim state, for the website's live copy of the scene (`WebExport`).
    var webParts: (body: SCNNode, segments: [SCNNode], head: SCNNode, jaw: SCNNode, mouth: SCNNode,
                   scales: SCNMaterial?, phase: Float, size: Float, headS: Float, ripple: Float,
                   calm: Float, trail: [SIMD3<Float>], legs: [(node: SCNNode, phase: Float)]) {
        (bodyNode, segments, head, jaw, mouth, words?.scales, phase, size, headS, ripple, calm, trail, limbs)
    }

    /// The head, for close-up renders: where it is and which way it faces (world).
    public var headWorld: SIMD3<Float> { head.simdWorldPosition }
    public var headForward: SIMD3<Float> { simd_normalize(head.simdConvertVector(SIMD3(0, 0, 1), to: nil)) }
    /// A point a little way down the body (world).
    public func bodyWorld(_ i: Int) -> SIMD3<Float> { segments[min(i, segments.count - 1)].simdWorldPosition }

    /// A point on the body (world): a segment, or the head for `segmentCount`.
    func part(_ i: Int) -> SIMD3<Float> { i < segments.count ? segments[max(i, 0)].simdPosition : head.simdPosition }

    /// Every part that sticks out the furthest (world): the spine, the head and the snout.
    var bodyPositions: [SIMD3<Float>] {
        segments.map(\.simdPosition) + [head.simdPosition, head.simdConvertPosition(SIMD3(0, 0, 0.3), to: nil)]
    }

    /// A point given in the head's own space, in the world (for riding along).
    public func headPoint(_ local: SIMD3<Float>) -> SIMD3<Float> { head.simdConvertPosition(local, to: nil) }

    /// 1 drawn … 0 gone: the dragon you ride fades away, so you look out through its eyes. Its fire
    /// still streams out ahead of you.
    var fade: Float = 1 {
        didSet {
            guard fade != oldValue, let w = words else { return }
            let v = NSNumber(value: fade)
            for m in w.all { m.setValue(v, forKey: "fade") }
            for n in [bodyNode] + segments { n.isHidden = fade <= 0.001 }
            head.childNodes.filter { $0 !== mouth }.forEach { $0.isHidden = fade <= 0.001 }
        }
    }

    /// Glow on the beat (each dragon has its own materials): `pulse` 0…1, and a band of
    /// light `wave` at world height `waveY` sweeping up the scene.
    func setGlow(pulse: Float, wave: Float, waveY: Float) {
        guard let w = words else { return }
        for m in w.words {
            m.setValue(NSNumber(value: pulse), forKey: "pulse")
            m.setValue(NSNumber(value: wave), forKey: "wave")
            m.setValue(NSNumber(value: waveY), forKey: "waveY")
        }
        w.eye.setValue(NSNumber(value: pulse * 2.2), forKey: "pulse")       // the eyes flare on the beat
        w.bone.setValue(NSNumber(value: pulse * 0.6), forKey: "pulse")
        w.claw.setValue(NSNumber(value: pulse * 0.6), forKey: "pulse")
        w.nostril.setValue(NSNumber(value: pulse * 2), forKey: "pulse")
    }

    /// A light sets off from the head and runs down to the tail (the first beat of each bar).
    func sendLight(_ strength: Float) { runners.append((0, strength)) }
    /// How long it takes to get there.
    private static let runFor: Float = 1.1

    /// Start somewhere round the flower (used at launch, before flying in).
    func setAngle(_ s: Float) { headS = s }

    /// Fly in from `from` (off screen), starting at time `start`, joining the orbit after `duration` s.
    func flyIn(from: SIMD3<Float>, start: Float, duration: Float) {
        entry = (start, duration, from, nil)
        isHidden = true
    }

    /// Where the head will be on its orbit `ahead` seconds from now (for choosing a side to fly in from).
    func orbitPoint(after ahead: Float) -> SIMD3<Float> {
        pathPoint(headS + ahead * Self.speed, sway + ahead)
    }

    /// Body thickness along its length (0 neck … 1 tail tip): a strong neck, a deep chest at the
    /// forelegs, a lean waist, haunches at the hind legs, then a long whip of a tail.
    static func radius(_ x: Float) -> Float {
        let base: Float = x < 0.12 ? 0.052 + 0.03 * smoothstep(0, 0.12, x)
                                   : 0.006 + 0.076 * pow(1 - (x - 0.12) / 0.88, 0.8)
        let chest = 0.014 * exp(-pow((x - 0.19) / 0.07, 2))
        let hips = 0.008 * exp(-pow((x - 0.5) / 0.05, 2))
        return base + chest + hips
    }

    private static let k = 1 / (lineHeight * Float(WordTexture.rows))
    private static let white = SIMD4<Float>(1, 1, 1, 1)

    // Scale colours (linear).
    static let dorsal = SIMD3<Float>(0.008, 0.36, 0.13)
    static let flank = SIMD3<Float>(0.02, 0.80, 0.17)
    static let belly = SIMD3<Float>(0.95, 0.50, 0.06)
    static let ember = SIMD3<Float>(1.0, 0.16, 0.02)

    /// Deep green along the spine, emerald on the sides, and underneath banded gold plates that burn like a
    /// furnace at the throat and chest. `s`: 0 neck … 1 tail; `angle`: round the body from the top of its back.
    static func bodyShade(_ s: Float, _ angle: Float) -> SIMD3<Float> {
        let up = cos(angle)
        // Big overlapping scales, each dark where it goes under the one in front and lit along its edge.
        let along = s * 34, round = angle / (2 * .pi) * 10
        let row = floor(round), f = along + (Int(row) % 2 == 0 ? 0 : 0.5)
        let edge = f - floor(f), side = abs(round - row - 0.5) * 2
        let scale = 0.62 + 0.62 * smoothstep(0.1, 0.95, edge) * (1 - 0.35 * side)
        var c = mixc(flank, dorsal, smoothstep(0.2, 0.95, up)) * scale
        let i = Int((s * Float(segmentCount - 1)).rounded())
        let fire = exp(-pow((s - 0.1) / 0.13, 2))
        let plate = mixc(belly, ember * 1.25, fire) * (i % 2 == 0 ? 1.1 : 0.7)
        c = mixc(c, plate, smoothstep(-0.25, -0.7, up))
        return c
    }

    // MARK: Writing the dragon

    /// Rebuild every part in the new title's words.
    func setWords(_ w: DragonWords) {
        words = w
        let v = NSNumber(value: fade)
        for m in w.all { m.setValue(v, forKey: "fade") }
        for s in segments { s.childNodes.forEach { $0.removeFromParentNode() } }
        limbs = []
        head.childNodes.filter { $0 !== jaw && $0 !== mouth }.forEach { $0.removeFromParentNode() }
        jaw.childNodes.forEach { $0.removeFromParentNode() }
        buildSpinesAndLimbs(w)
        buildHead(w)
    }

    private static func curve(_ n: Int = 8, _ f: (Float) -> SIMD3<Float>) -> [SIMD3<Float>] {
        (0...n).map { f(Float($0) / Float(n)) }
    }

    /// A tapering spike or claw along `path`, brighter towards its point.
    private static func spike(_ mb: inout MeshBuilder, _ path: [SIMD3<Float>], _ r0: Float, sides: Int = 6) {
        mb.tube(path: path, sides: sides, radius: { r0 * pow(1 - $0, 1.15) + 0.0007 }, color: { hot($0) },
                alongScale: 1 / (0.015 * 40), aroundRepeat: 2 / 40)
    }

    /// From a dull root to a bright point.
    private static func hot(_ t: Float) -> SIMD4<Float> { SIMD4(SIMD3(repeating: 0.6 + 0.6 * t), 1) }

    /// A blade of the crest: a fin swept back from the spine, dark ember at its root and burning gold along
    /// its edge. `root`: the middle of its foot; `out`: the way it stands; `chord`: how long its foot is.
    private static func blade(_ mb: inout MeshBuilder, root: SIMD3<Float>, out: SIMD3<Float>, height: Float, chord: Float, row: Int) {
        let k = 1 / (0.02 * Float(WordTexture.rows))
        mb.surface(rows: 10, cols: 6, twoSided: false, thickness: 0, position: { u, v in
            let half = chord / 2 * pow(1 - u, 0.75) + 0.0008
            let back = -height * (0.35 * u + 0.75 * u * u)                       // raked back, more so at the tip
            return root + out * (height * u) + SIMD3(0, 0, back + v * half)
        }, color: { u, v in
            let edge = max(smoothstep(0.35, 1, abs(v)), smoothstep(0.5, 1, u))
            return SIMD4(mixc(SIMD3(0.75, 0.13, 0.02), SIMD3(1.0, 0.62, 0.12), edge) * (0.65 + 0.5 * edge), 1)
        }, uv: { u, v, p in SIMD2(u * height * 1.35 * k, (Float(row) + 0.5) / 40 + v * chord / 2 * k) })
    }

    /// How tall the crest stands at each point down the body (0 neck … 1 tail): a low ruff behind the skull,
    /// rising to its full height over the shoulders and falling away along the tail.
    static func crestHeight(_ x: Float) -> Float {
        (0.022 + 0.115 * exp(-pow((x - 0.2) / 0.16, 2)) + 0.05 * exp(-pow((x - 0.52) / 0.14, 2)))
    }

    private func buildSpinesAndLimbs(_ w: DragonWords) {
        let n = Self.segmentCount
        for i in 1..<(n - 3) {
            let x = Float(i) / Float(n - 1)
            let r = Self.radius(x)
            var quills = MeshBuilder(), crest = MeshBuilder()
            if i <= 7 {
                // A mane of quills down the neck, raked hard back.
                for th: Float in [-1.0, -0.5, 0.5, 1.0] {
                    let dir = SIMD3<Float>(sin(th), cos(th), 0)
                    let len = (0.13 - 0.009 * Float(i)) * (abs(th) < 0.75 ? 1 : 0.8)
                    let base = dir * r * 0.85
                    Self.spike(&quills, Self.curve(7) { t in
                        base + dir * len * (0.5 * t - 0.12 * t * t) + SIMD3(0, 0, -len * 0.95 * t)
                    }, 0.0085)
                }
            }
            if i % 2 == 0 {
                let h = Self.crestHeight(x)
                Self.blade(&crest, root: SIMD3(0, r * 0.93, 0), out: SIMD3(0, 1, 0), height: h, chord: 0.055 + 0.5 * h, row: i * 3)
                if x > 0.12, x < 0.62 {                                          // smaller ones down either side of it
                    for side: Float in [-1, 1] {
                        let out = SIMD3<Float>(side * sin(0.62), cos(0.62), 0)
                        Self.blade(&crest, root: out * r * 0.95 + SIMD3(0, 0, -0.03), out: out, height: h * 0.42,
                                   chord: 0.03 + 0.4 * h, row: i * 3 + 5)
                    }
                }
            }
            if !quills.idx.isEmpty { segments[i].addChildNode(SCNNode(geometry: quills.geometry(w.gold))) }
            if !crest.idx.isEmpty { segments[i].addChildNode(SCNNode(geometry: crest.geometry(w.fins))) }
        }
        addLegs(to: segments[Self.frontLegs], radius: Self.radius(Float(Self.frontLegs) / Float(n - 1)), scale: 1.2, phase: 0, w)
        addLegs(to: segments[Self.hindLegs], radius: Self.radius(Float(Self.hindLegs) / Float(n - 1)), scale: 1.4, phase: 2.2, w)
        addTail(to: segments[n - 1], w)
    }

    /// A powerful limb held tucked under the body: a heavy upper leg down and back to the elbow
    /// (with a spur), a forearm reaching forward, and a grasping hand of four hooked ivory talons. Each
    /// hangs from its own shoulder, so it can paddle.
    private func addLegs(to seg: SCNNode, radius r: Float, scale L: Float, phase: Float, _ w: DragonWords) {
        for side: Float in [-1, 1] {
            var limb = MeshBuilder(), claws = MeshBuilder(), spurs = MeshBuilder()
            let shoulder = SIMD3<Float>(side * r * 0.7, -r * 0.35, 0.01)
            let elbow = SIMD3<Float>(side * 0.055, -0.075, -0.09) * L
            let wrist = elbow + SIMD3<Float>(side * 0.01, -0.05, 0.085) * L
            let path = Self.curve(16) { t in
                if t < 0.5 {
                    let u = t / 0.5
                    return elbow * u + SIMD3(0, 0.014 * sin(u * .pi), 0) * L
                }
                let u = (t - 0.5) / 0.5
                return elbow + (wrist - elbow) * u + SIMD3(0, -0.008 * sin(u * .pi), 0) * L
            }
            limb.tube(path: path, sides: 12, radius: { t in
                (0.036 - 0.021 * t) * L + 0.014 * L * sin(min(t / 0.48, 1) * .pi)       // heavy thigh
            }, color: { t in SIMD4(SIMD3(repeating: 0.75 + 0.35 * t), 1) }, alongScale: Self.k, aroundRepeat: 7 / 40)
            Self.spike(&spurs, Self.curve(6) { t in elbow + SIMD3<Float>(side * 0.01 * t, 0.02 * t, -0.075 * t) * L }, 0.013 * L)
            for (spread, back) in [(-0.45, false), (0.0, false), (0.45, false), (0.0, true)] as [(Float, Bool)] {
                let a = spread * side
                let dir = simd_normalize(back ? SIMD3<Float>(side * 0.3, -0.35, -1) : SIMD3<Float>(sin(a), -0.25, cos(a)))
                let knuckle = wrist + dir * (back ? 0.014 : 0.03) * L
                limb.tube(path: [wrist, (wrist + knuckle) / 2, knuckle], sides: 6, radius: { _ in 0.0095 * L },
                          color: { _ in Self.white }, alongScale: Self.k, aroundRepeat: 2 / 40)
                Self.spike(&claws, Self.curve(8) { t in knuckle + dir * 0.045 * L * t + SIMD3(0, -0.04 * L * t * t, 0) }, 0.0085 * L)
            }
            let leg = SCNNode()
            leg.simdPosition = shoulder
            leg.addChildNode(SCNNode(geometry: limb.geometry(w.skin)))
            leg.addChildNode(SCNNode(geometry: claws.geometry(w.claw)))
            leg.addChildNode(SCNNode(geometry: spurs.geometry(w.gold)))
            seg.addChildNode(leg)
            limbs.append((leg, phase + (side > 0 ? .pi : 0)))
        }
    }

    /// The tail ends in a barbed blade, crossed by a second one standing upright so that it shows from
    /// every side, with spikes at its root.
    private func addTail(to seg: SCNNode, _ w: DragonWords) {
        var blades = MeshBuilder(), spikes = MeshBuilder()
        for (len, wide, upright) in [(0.36, 0.1, false), (0.3, 0.075, true)] as [(Float, Float, Bool)] {
            blades.surface(rows: 28, cols: 8, twoSided: false, thickness: 0, position: { u, v in
                var half = wide * self.size * sin(.pi * pow(u, 0.6)) * (1 - 0.2 * u)
                half *= 1 + 0.22 * max(0, sin(u * .pi * 7))                            // backward barbs
                let across = v * half, z = 0.02 - len * self.size * u
                return upright ? SIMD3(0, across, z) : SIMD3(across, 0.012 * (1 - v * v), z)
            }, color: { u, v in
                let edge = max(smoothstep(0.4, 1, abs(v)), smoothstep(0.6, 1, u))
                return SIMD4(mixc(SIMD3(0.75, 0.13, 0.02), SIMD3(1.0, 0.62, 0.12), edge) * (0.65 + 0.5 * edge), 1)
            }, uv: { _, _, p in SIMD2(-p.z * Self.k, (upright ? p.y : p.x) * Self.k) })
        }
        for side: Float in [-1, 1] {
            Self.spike(&spikes, Self.curve(6) { t in SIMD3(side * 0.08 * t, 0.012 * t, -0.02 - 0.09 * t) * self.size }, 0.009)
        }
        seg.addChildNode(SCNNode(geometry: blades.geometry(w.fins)))
        seg.addChildNode(SCNNode(geometry: spikes.geometry(w.gold)))
    }

    // MARK: Head

    /// Jaw hinge, head-local.
    static let hinge = SIMD3<Float>(0, -0.032, -0.06)
    /// Head-local z for s (0 back of the skull … 1 tip of the snout).
    static func hz(_ s: Float) -> Float { -0.10 + 0.36 * s }
    private static func backRound(_ s: Float) -> Float { 0.6 + 0.4 * sqrt(min(1, s / 0.07)) }
    private static func tipRound(_ s: Float, _ p: Float) -> Float { sqrt(max(0, 1 - pow(s, p))) }
    /// Half-width: a broad cranium, cheekbones, narrowing to a blunt, brutal snout.
    static func headW(_ s: Float) -> Float {
        let w: Float = s < 0.2 ? 0.062 + 0.024 * sin(s / 0.2 * .pi / 2)
                               : 0.088 - 0.044 * pow(smoothstep(0.2, 1, s), 0.8)
        return w * tipRound(s, 12) * backRound(s)
    }
    static func headTop(_ s: Float) -> Float { (0.08 - 0.038 * smoothstep(0.24, 0.9, s)) * tipRound(s, 12) * backRound(s) }
    static func headBottom(_ s: Float) -> Float { -(0.038 - 0.01 * s) * tipRound(s, 14) * backRound(s) }

    /// The skull: squared in section with a flat palate, heavy angry brow ridges over the eyes
    /// (further back at the outside, lower towards the snout), flaring cheekbones, a ridge down the
    /// snout and bumps over the nostrils. s: 0 back … 1 tip; a: angle round the head.
    static func skull(_ s: Float, _ a: Float) -> SIMD3<Float> {
        let c = cos(a), sn = sin(a)
        let ce = copysign(pow(abs(c), 0.5), c), se = copysign(pow(abs(sn), 0.5), sn)
        let lat = abs(ce)
        var x = headW(s) * ce
        var y = sn > 0 ? headTop(s) * se : -headBottom(s) * se
        if sn > 0 {
            let sb = 0.40 - 0.13 * lat
            let brow = exp(-pow((s - sb) / 0.05, 2)) * smoothstep(0.15, 0.7, lat) * smoothstep(0.15, 0.6, sn)
            y += 0.03 * brow * (0.5 + 0.5 * lat)
            x += copysign(0.014, c) * brow * smoothstep(0.55, 0.95, lat)
            y += 0.006 * pow(sn, 18) * smoothstep(0.42, 0.7, s)
            y += 0.011 * exp(-pow((s - 0.9) / 0.05, 2)) * smoothstep(0.3, 0.8, lat)
        }
        x += copysign(0.013, c) * exp(-pow((s - 0.16) / 0.07, 2)) * exp(-pow(sn / 0.55, 2))
        return SIMD3(x, y, hz(s))
    }

    /// The lower jaw (head-local): deep at the back where the muscles are, thinning to the chin.
    static func jawPoint(_ s: Float, _ a: Float) -> SIMD3<Float> {
        let ss = 0.06 + 0.9 * s
        let c = cos(a), sn = sin(a)
        let ce = copysign(pow(abs(c), 0.55), c), se = copysign(pow(abs(sn), 0.55), sn)
        let top = headBottom(ss) + 0.002
        let depth = (0.04 - 0.024 * ss + 0.012 * exp(-pow((ss - 0.12) / 0.08, 2))) * tipRound(s, 10)
        let y = sn > 0 ? top + 0.003 * se : top + depth * se
        return SIMD3(headW(ss) * 0.88 * ce * tipRound(s, 12), y, hz(ss))
    }

    private func buildHead(_ w: DragonWords) {
        // Each side of the head is its own sheet, so that its words read the right way up, and the right way
        // round, whichever side is seen. (Angles run backwards round the head so the faces point outwards.)
        var skull = MeshBuilder(), jm = MeshBuilder()
        for right in [true, false] {
            func angle(_ v: Float) -> Float { -(right ? v / 2 : 1 + v / 2) * .pi }
            func words(_ u: Float, _ v: Float, length: Float, round: Float) -> SIMD2<Float> {
                let k = Self.headScale * Self.k * 1.4, down = (1 + (right ? v : -v)) / 2 * .pi * round * k
                return SIMD2((right ? 1 - u : u) * length * k, down + (right ? 0 : 11 / 40))
            }
            skull.surface(rows: 44, cols: 24, twoSided: false, thickness: 0, position: { u, v in
                Self.skull(u, angle(v))
            }, color: { u, v in
                let sn = sin(angle(v)), lat = abs(cos(angle(v)))
                var c = mixc(Self.flank, Self.dorsal, smoothstep(0.55, 0.98, sn))
                c = mixc(c, Self.belly, 0.6 * exp(-pow((sn + 0.15) / 0.09, 2)))                  // gold lip line
                // Fire behind the brows and down the cheeks, cooling to green along the muzzle.
                c = mixc(c, Self.belly, 0.4 * exp(-pow((u - 0.26) / 0.1, 2)) * smoothstep(0.75, 0.2, abs(sn - 0.2)))
                c = mixc(c, Self.ember, smoothstep(-0.35, -0.7, sn) * smoothstep(0.95, 0.6, lat)) // glowing palate
                return SIMD4(c, 1)
            }, uv: { u, v, _ in words(u, v, length: 0.36, round: 0.09) })
            jm.surface(rows: 30, cols: 16, twoSided: false, thickness: 0, position: { u, v in
                Self.jawPoint(u, angle(v)) - Self.hinge
            }, color: { u, v in
                let sn = sin(angle(v)), lat = abs(cos(angle(v)))
                var c = mixc(Self.flank, Self.belly, smoothstep(-0.25, -0.7, sn))                 // gold throat
                // The fire in its gullet lights the back of the mouth.
                let mouth = smoothstep(0.2, 0.6, sn) * smoothstep(0.95, 0.6, lat)
                c = mixc(c, mixc(Self.ember, Self.belly, smoothstep(0.5, 0, u)) * (1.7 - u), mouth)
                return SIMD4(c, 1)
            }, uv: { u, v, _ in words(u, v, length: 0.32, round: 0.055) })
        }
        head.addChildNode(SCNNode(geometry: skull.geometry(w.scales)))
        jaw.addChildNode(SCNNode(geometry: jm.geometry(w.scales)))

        var teeth = MeshBuilder(), lowTeeth = MeshBuilder()
        var horns = MeshBuilder(), jawSpikes = MeshBuilder()
        for side: Float in [-1, 1] {
            // Upper fangs, curving back, with a long canine near the front.
            for (s, len) in [(0.48, 0.011), (0.56, 0.013), (0.64, 0.015), (0.72, 0.017), (0.83, 0.034), (0.91, 0.014)] as [(Float, Float)] {
                let base = SIMD3<Float>(side * Self.headW(s) * 0.84, Self.headBottom(s) + 0.002, Self.hz(s))
                Self.spike(&teeth, Self.curve(6) { t in base + SIMD3(-side * 0.002 * t, -len * t, -len * 0.3 * t * t) },
                           len > 0.03 ? 0.0068 : 0.0042 + 0.06 * len, sides: 6)
            }
            for (s, len) in [(0.5, 0.01), (0.6, 0.012), (0.7, 0.014), (0.78, 0.024), (0.88, 0.012)] as [(Float, Float)] {
                let p = Self.jawPoint(s, side > 0 ? 0.25 : .pi - 0.25) - Self.hinge
                let base = SIMD3<Float>(p.x * 0.92, p.y, p.z)
                Self.spike(&lowTeeth, Self.curve(6) { t in base + SIMD3(0, len * t, len * 0.15 * t * t) },
                           len > 0.02 ? 0.0058 : 0.0038 + 0.05 * len, sides: 6)
            }
            // Main horns: long, swept back, gnarled, the tips curling up.
            let hb = SIMD3<Float>(side * 0.042, Self.headTop(0.13) * 0.85, Self.hz(0.13))
            horns.tube(path: Self.curve(20) { t in
                hb + SIMD3(side * (0.03 * t + 0.015 * t * t), 0.1 * t - 0.03 * t * t + 0.035 * t * t * t, -0.36 * t)
            }, sides: 12, radius: { t in (0.026 * pow(1 - t, 1.05) + 0.0018) * (1 + 0.12 * sin(t * 40) * (1 - t)) },
                       color: { Self.hot($0) }, alongScale: 1 / (0.02 * 40), aroundRepeat: 5 / 40)
            // A second, shorter pair below them.
            let hb2 = SIMD3<Float>(side * 0.075, 0.018, Self.hz(0.07))
            Self.spike(&horns, Self.curve(8) { t in hb2 + SIMD3(side * 0.05 * t, -0.012 * t + 0.03 * t * t, -0.21 * t) }, 0.014)
            // Brow blades: the angry V over each eye, running back into a spike.
            let bi = Self.skull(0.395, 1.45) + SIMD3(0, 0.004, 0)
            let bo = Self.skull(0.29, 0.785) + SIMD3(0, 0.006, 0)
            let bs = bo + SIMD3(0.018, 0.022, -0.075)
            horns.tube(path: Self.curve(14) { t in
                let p = t < 0.6 ? bi + (bo - bi) * (t / 0.6) : bo + (bs - bo) * ((t - 0.6) / 0.4)
                return SIMD3(side * p.x, p.y, p.z)
            }, sides: 6, radius: { t in t < 0.6 ? 0.003 + 0.006 * (t / 0.6) : 0.009 * (1 - (t - 0.6) / 0.4) + 0.0012 },
                       color: { _ in Self.white }, alongScale: 1 / (0.015 * 40), aroundRepeat: 2 / 40)
            // A frill of spikes fanning back from each cheek.
            let cheek = SIMD3<Float>(side * 0.083, -0.006, Self.hz(0.17))
            for (d, len) in [(SIMD3<Float>(0.55, 0.25, -1), 0.11), (SIMD3<Float>(0.75, -0.1, -0.85), 0.095),
                             (SIMD3<Float>(0.6, -0.45, -0.75), 0.075)] as [(SIMD3<Float>, Float)] {
                let dir = simd_normalize(SIMD3(side * d.x, d.y, d.z))
                Self.spike(&horns, Self.curve(6) { t in cheek + dir * len * 1.15 * t }, 0.009)
            }
            // Spikes at the corners of the jaw.
            let jc = Self.jawPoint(0.08, side > 0 ? -0.35 : .pi + 0.35) - Self.hinge
            let jd = simd_normalize(SIMD3<Float>(side * 0.45, -0.35, -1))
            Self.spike(&jawSpikes, Self.curve(6) { t in jc + jd * 0.08 * t }, 0.007)
        }
        // A short horn on the nose, a crest on the skull, and spikes under the chin.
        let nb = SIMD3<Float>(0, Self.headTop(0.85) + 0.003, Self.hz(0.85))
        Self.spike(&horns, Self.curve(6) { t in nb + SIMD3(0, 0.026 * t, 0.004 * t - 0.012 * t * t) }, 0.0058)
        for s: Float in [0.06, 0.2] {
            let cb = SIMD3<Float>(0, Self.headTop(s), Self.hz(s))
            Self.spike(&horns, Self.curve(6) { t in cb + SIMD3(0, 0.045 * t, -0.08 * t * t) }, 0.0095)
        }
        for s: Float in [0.55, 0.7, 0.85] {
            let cb = Self.jawPoint(s, -.pi / 2) - Self.hinge
            Self.spike(&jawSpikes, Self.curve(5) { t in cb + SIMD3(0, -0.022 * t, -0.03 * t) }, 0.0045)
        }
        head.addChildNode(SCNNode(geometry: teeth.geometry(w.bone)))
        head.addChildNode(SCNNode(geometry: horns.geometry(w.gold)))
        jaw.addChildNode(SCNNode(geometry: lowTeeth.geometry(w.bone)))
        jaw.addChildNode(SCNNode(geometry: jawSpikes.geometry(w.gold)))

        // Narrow, slanted eyes burning under the brows, white-hot round a thin slit pupil, and nostrils
        // smouldering at the tip of the snout. (Only the outer half of each eye is made, so the far one never
        // shows through the hollow head.)
        for side: Float in [-1, 1] {
            var p = Self.skull(0.3, 0.3)
            p.x = side * (p.x - 0.002)
            var lens = MeshBuilder()
            lens.surface(rows: 12, cols: 32, twoSided: false, thickness: 0, position: { u, v in
                let r = u * .pi / 2, a = side * v * .pi                       // from the middle of the eye out to its edge
                let slant = 0.0085 * sin(r) * sin(a)
                return SIMD3(side * 0.006 * cos(r), slant, 0.021 * sin(r) * cos(a))
            }, color: { u, v in
                let r = sin(u * .pi / 2), z = r * cos(v * .pi), y = r * sin(v * .pi)
                let slit = smoothstep(0.13, 0.24, abs(z) + 0.09 * y * y)
                let heat = mixc(SIMD3(1.3, 0.72, 0.1), SIMD3(1.0, 0.2, 0.01), smoothstep(0.15, 0.8, abs(z)))
                return SIMD4(heat * slit, 1)
            })
            let eye = SCNNode(geometry: lens.geometry(w.eye))
            eye.simdPosition = p
            eye.simdEulerAngles = SIMD3(0.4, -side * 0.28, 0)
            head.addChildNode(eye)
            var q = Self.skull(0.93, 0.5)
            q.x *= side
            let nostril = SCNNode(geometry: SCNSphere(radius: 0.004))
            nostril.geometry?.firstMaterial = w.nostril
            nostril.simdScale = SIMD3(0.9, 0.5, 1.8)
            nostril.simdPosition = q
            nostril.simdEulerAngles = SIMD3(0, -side * 0.5, 0)
            head.addChildNode(nostril)
        }
    }

    // MARK: Fire

    private static let dot: CGImage = {
        let s = 64
        let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.3), CGColor(gray: 1, alpha: 0)] as CFArray,
                           locations: [0, 0.3, 1])!
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s) / 2, options: [])
        return ctx.makeImage()!
    }()

    private static func fireColors(_ alpha: CGFloat = 1) -> SCNParticlePropertyController {
        let anim = CAKeyframeAnimation()
        anim.values = [NSColor(srgbRed: 1, green: 0.97, blue: 0.7, alpha: alpha),
                       NSColor(srgbRed: 1, green: 0.62, blue: 0.12, alpha: alpha),
                       NSColor(srgbRed: 0.9, green: 0.2, blue: 0.04, alpha: alpha * 0.8),
                       NSColor(srgbRed: 0.3, green: 0.02, blue: 0.0, alpha: 0)]
        anim.keyTimes = [0, 0.3, 0.7, 1]
        anim.duration = 1
        return SCNParticlePropertyController(animation: anim)
    }

    private static func grow(_ from: CGFloat, _ to: CGFloat) -> SCNParticlePropertyController {
        let anim = CAKeyframeAnimation()
        anim.values = [from, to]
        anim.keyTimes = [0, 1]
        anim.duration = 1
        return SCNParticlePropertyController(animation: anim)
    }

    /// Where the fire comes from: the mouth, in the world (it breathes along the mouth's +z).
    var mouthWorld: simd_float4x4 { mouth.simdWorldTransform }

    /// A stream of fire made of the title's letters, and its glow. The scene breathes it from a node of
    /// its own that follows this mouth: a dragon is replaced when the song changes, and SceneKit must
    /// never be left with flames belonging to a node that is gone (that crashed the app).
    func fire() -> [SCNParticleSystem] {
        guard let w = words else { return [] }
        let letters = SCNParticleSystem()
        letters.particleImage = w.fireSheet
        letters.imageSequenceColumnCount = w.fireFrames
        letters.imageSequenceRowCount = 1
        letters.imageSequenceInitialFrame = 0
        letters.imageSequenceInitialFrameVariation = CGFloat(w.fireFrames)
        letters.imageSequenceFrameRate = 0
        letters.birthRate = 300
        letters.emissionDuration = 1.3
        letters.loops = false
        letters.particleLifeSpan = 1.0
        letters.particleLifeSpanVariation = 0.3
        letters.particleVelocity = 3.0
        letters.particleVelocityVariation = 0.7
        letters.emittingDirection = SCNVector3(0, 0, 1)
        letters.spreadingAngle = 16
        letters.particleSize = 0.14
        letters.particleSizeVariation = 0.03
        letters.particleAngleVariation = 50
        letters.particleAngularVelocityVariation = 160
        letters.acceleration = SCNVector3(0, 0.6, 0)
        letters.dampingFactor = 0.6
        letters.blendMode = .additive
        letters.isLightingEnabled = false
        letters.propertyControllers = [.color: Self.fireColors(), .size: Self.grow(0.12, 0.38)]

        let glow = SCNParticleSystem()
        glow.particleImage = Self.dot
        glow.birthRate = 260
        glow.emissionDuration = 1.3
        glow.loops = false
        glow.particleLifeSpan = 0.7
        glow.particleVelocity = 2.6
        glow.emittingDirection = SCNVector3(0, 0, 1)
        glow.spreadingAngle = 10
        glow.particleSize = 0.08
        glow.acceleration = SCNVector3(0, 0.5, 0)
        glow.blendMode = .additive
        glow.isLightingEnabled = false
        glow.propertyControllers = [.color: Self.fireColors(0.7), .size: Self.grow(0.1, 0.5)]
        return [letters, glow]
    }

    // MARK: Motion

    static let speed: Float = 0.55          // radians of orbit per second
    private static let lungeEvery: Float = 6.5

    /// The orbit: round the flower's own axis, spiralling slowly up past the bloom and down past
    /// the leaves (one full rise and fall every two turns), always further out than the flower
    /// reaches at that height, so a dragon never passes through it.
    func pathPoint(_ s: Float, _ t: Float) -> SIMD3<Float> {
        let c = clearance
        let mid = (c.high + c.low) / 2, span = (c.high - c.low) / 2
        let y = mid + span * 0.9 * sin(0.5 * s + phase) + 0.06 * sin(3.1 * s + t * 0.4 + phase)
        let r = (c.at(y) + 0.12 * size) * (1 + 0.035 * sin(2 * s + phase)) + surgeOut
        return SIMD3(c.centre.x + r * cos(s), y, c.centre.z + r * sin(s))
    }

    /// Push the head's new position onto the trail and drop what the body no longer needs.
    private func advanceTrail(to p: SIMD3<Float>) {
        if trail.isEmpty || simd_distance(trail[0], p) > 0.004 { trail.insert(p, at: 0) } else { trail[0] = p }
        let need = Float(segments.count + 2) * segLength + 0.3
        var total: Float = 0
        for i in 1..<max(trail.count, 1) {
            total += simd_distance(trail[i - 1], trail[i])
            if total > need { trail.removeSubrange((i + 1)...); break }
        }
    }

    /// Lay a straight trail behind `p`, pointing away along `back` (before a fly-in, or at the start).
    private func fillTrail(at p: SIMD3<Float>, back: SIMD3<Float>) {
        let len = Float(segments.count + 2) * segLength + 0.3
        trail = stride(from: Float(0), through: len, by: 0.03).map { p + back * $0 }
    }

    /// `count` points along the trail, `segLength` apart, starting at the head.
    private func bodyPoints(_ count: Int) -> [SIMD3<Float>] {
        var out: [SIMD3<Float>] = [trail[0]]
        out.reserveCapacity(count)
        var want = segLength, have: Float = 0, i = 1
        while out.count < count && i < trail.count {
            let a = trail[i - 1], b = trail[i]
            let d = simd_distance(a, b)
            if have + d >= want {
                let f = (want - have) / max(d, 1e-5)
                out.append(a + (b - a) * f)
                want += segLength
            } else {
                have += d
                i += 1
            }
        }
        while out.count < count {                               // trail still short: carry straight on
            let n = out.count
            let dir = n > 1 ? simd_normalize(out[n - 1] - out[n - 2]) : SIMD3<Float>(0, 0, -1)
            out.append(out[n - 1] + dir * segLength)
        }
        return out
    }

    /// The line with any sudden bend in it (where the dragon swung out on a drop, say) spread over its
    /// neighbours, so that the body flows round it instead of kinking as it passes. The ends stay put.
    private static func eased(_ line: [SIMD3<Float>]) -> [SIMD3<Float>] {
        var out = line
        for _ in 0..<3 {
            let p = out
            for i in 1..<(p.count - 1) { out[i] = (p[i - 1] + p[i] * 2 + p[i + 1]) / 4 }
        }
        return out
    }

    /// Advance the swim. `surge` speeds it up (big drops), `jawOpen` 0…1 (breathing fire).
    func update(time t: Float, dt: Float, surge: Float, jawOpen: Float) {
        // Each of these goes round and round, so it is never too big a number to add a frame to exactly.
        headS = (headS + dt * Self.speed * (1 + 0.6 * surge)).truncatingRemainder(dividingBy: 20 * .pi)
        ripple = (ripple + dt * (3.6 + 1.6 * surge)).truncatingRemainder(dividingBy: 20 * .pi)
        sway = (sway + dt).truncatingRemainder(dividingBy: Self.swayRound)
        sinceLunge = (sinceLunge + dt).truncatingRemainder(dividingBy: Self.lungeEvery)
        // Ease towards the new flower's shape so a new song never makes the dragons jump.
        clearance.approach(targetClearance, min(dt * 1.2, 1))

        var p = pathPoint(headS, sway)
        if var e = entry {
            if t < e.start { isHidden = true; return }
            if e.offset == nil {
                e.offset = e.from - p
                fillTrail(at: e.from, back: simd_normalize(e.offset!))
                isHidden = false
            }
            let u = min((t - e.start) / e.duration, 1)
            let ease = u * u * u * (u * (u * 6 - 15) + 10)            // smootherstep
            p += e.offset! * (1 - ease)
            entry = u >= 1 ? nil : e
        }
        if trail.isEmpty { fillTrail(at: p, back: simd_normalize(p - pathPoint(headS + 0.05, sway))) }
        advanceTrail(to: p)

        // Every few seconds the dragon eyes the flower and lunges a little towards it (never into it):
        // a smooth swell and ease-back over 1.5 s, so the head turns, it never snaps.
        calm = entry == nil ? min(calm + dt / 1.5, 1) : 0
        let u = sinceLunge / 1.5
        let strike: Float = u < 1 ? pow(sin(.pi * u), 2) * calm * calm * (3 - 2 * calm) : 0

        // The spine, rippling from side to side and gently up and down as it swims.
        let line = Self.eased(bodyPoints(segments.count + 1)), neck = simd_normalize(line[0] - line[1])
        crown = Spine.upright(simd_normalize(crown - neck * simd_dot(crown, neck)), neck, min(dt * 3, 1))
        let spine = Spine(line, crown: crown).moved { i, right in
            let x = Float(i) / Float(segments.count)
            return right * (-0.08 * sin(Float(i) * 0.3 - ripple) * smoothstep(0, 0.15, x))
                + SIMD3(0, 0.045, 0) * cos(Float(i) * 0.22 - sway * 2.6) * smoothstep(0, 0.2, x)
        }
        runners = runners.compactMap { $0.age > Self.runFor ? nil : ($0.age + dt, $0.light) }
        if let w = words {
            bodyNode.geometry = skin.geometry(on: spine, material: w.scales, light: runners.isEmpty ? nil : { x in
                self.runners.reduce(1) { sum, r in
                    let d = (x - (r.age / Self.runFor * 1.3 - 0.12)) / 0.085
                    return sum + r.light * exp(-d * d)
                }
            })
        }
        for (i, seg) in segments.enumerated() { seg.simdTransform = spine.frame(i) }      // (its last point is past the tail)
        for l in limbs {                                              // an unhurried paddle, in step with the ripple
            let a = ripple * 0.5 + l.phase
            l.node.simdEulerAngles = SIMD3(0.17 * sin(a), 0, 0.05 * cos(a))
        }
        let forward = spine.ahead[0], top = spine.up[0]
        let c = clearance.centre
        let toRose = simd_normalize(SIMD3(c.x, spine.at[0].y, c.z) - spine.at[0])
        let aim = simd_normalize(forward + toRose * 0.5 * strike + top * (0.06 * sin(sway * 1.3 + phase) - 0.12 * strike))
        let headUp = simd_normalize(top - aim * simd_dot(top, aim))
        head.simdPosition = spine.at[0] + forward * 0.08 + toRose * 0.04 * strike
        head.simdOrientation = simd_quatf(simd_float3x3(simd_cross(headUp, aim), headUp, aim))
        // A low snarl all the time, showing the fangs; wide open when striking or breathing fire.
        jaw.simdEulerAngles.x = 0.2 + 0.4 * max(jawOpen, strike)
    }
}

/// How far from the flower's axis the dragons keep at each height (world units), and the heights
/// they swim between. Made from the flower's measured shape.
struct Clearance {
    static let yMin: Float = -4.5, yMax: Float = 3.5, bins = 64
    var radius: [Float] = Array(repeating: 1.7, count: bins)
    var low: Float = -1.6
    var high: Float = 1.6
    var centre = SIMD3<Float>(1.2, 0.3, 0)

    static func y(ofBin b: Int) -> Float { yMin + (yMax - yMin) * Float(b) / Float(bins - 1) }

    /// The radius at height `y`, a smooth curve through the bins (Catmull-Rom), so the orbit turns
    /// in gentle curves instead of kinking at every bin.
    func at(_ y: Float) -> Float {
        let f = (y - Self.yMin) / (Self.yMax - Self.yMin) * Float(Self.bins - 1)
        let i = Int(floor(f)), w = f - Float(i)
        func r(_ k: Int) -> Float { radius[min(max(k, 0), Self.bins - 1)] }
        let p0 = r(i - 1), p1 = r(i), p2 = r(i + 1), p3 = r(i + 2)
        let w2 = w * w, w3 = w2 * w
        return 0.5 * (2 * p1 + (p2 - p0) * w + (2 * p0 - 5 * p1 + 4 * p2 - p3) * w2 + (3 * p1 - p0 - 3 * p2 + p3) * w3)
    }

    /// Smooth the radii without ever letting them shrink below what the flower needs: widen each bin
    /// to its neighbours' maximum, then blur within that width.
    mutating func smoothOut(reach: Int = 4) {
        let raw = radius
        let widened = raw.indices.map { b in (max(0, b - reach)...min(Self.bins - 1, b + reach)).map { raw[$0] }.max()! }
        radius = widened.indices.map { b in
            var sum: Float = 0, wsum: Float = 0
            for k in -reach...reach {
                let j = min(max(b + k, 0), Self.bins - 1)
                let w = exp(-Float(k * k) / (2 * 2.2 * 2.2))
                sum += widened[j] * w; wsum += w
            }
            return sum / wsum
        }
    }

    mutating func approach(_ o: Clearance, _ k: Float) {
        for i in radius.indices { radius[i] += (o.radius[i] - radius[i]) * k }
        low += (o.low - low) * k
        high += (o.high - high) * k
        centre += (o.centre - centre) * k
    }
}

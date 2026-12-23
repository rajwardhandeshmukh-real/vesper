import SceneKit
import AppKit
import simd

/// The whole 3D picture: the flower, three dragons, the dark moving backdrop, camera and lights.
///
/// Threading: `tick` runs on SceneKit's render thread (once per drawn frame), so motion is perfectly
/// even. Everything else — `beat`, `drop`, `show` — may be called from any thread: it is queued and
/// applied at the start of the next frame. New flowers are built on a background queue.
///
/// Music reactions. Nothing listens to the Mac's sound: the beats come from the song's tempo and
/// its synced lyrics (`Rhythm`), played against the song's clock.
///  • every beat: a glow, brightest on the beat itself; the first beat of each bar also sends a band
///    of light up the flower and a ripple through the background, whose colours flow faster with
///    the beat
///  • the burst, once, in the song's last second: everything at its brightest, a strong band of
///    light and ripple, and the dragons surge
///  • the petals fall one by one through the song, the last one gone as it ends
///  • as the song ends, the dragons breathe fire made of the title's letters
public final class BloomScene {
    public let scene = SCNScene()
    public let cameraNode = SCNNode()
    let holder = SCNNode()
    private(set) var flower: FlowerNode?
    /// Where the bloom sits in the world (for framing stills and the icon).
    public var flowerHeadPosition: SIMD3<Float>? { flower?.headPivot.simdWorldPosition }
    private var outgoing: [(node: FlowerNode, t: Float)] = []
    private(set) public var dragons: [DragonNode] = []
    /// Each dragon's fire is breathed from one of these. They belong to the scene and live as long as
    /// it does, following their dragon's mouth, so replacing a dragon never frees a node with flames.
    private(set) var flames: [SCNNode] = []
    private let rim = SCNNode()
    private let fallLayer = SCNNode()
    private let backdrop = SCNNode()
    private var falling: [Falling] = []

    public private(set) var time: Float = 0
    private var grow: Float = 1
    private var spin: Float = 0
    private var yaw: Float = 0
    /// The burst makes the dragons surge: `surgeGoal` jumps and fades; `surge` follows it like a spring,
    /// so their speed and reach swell and settle without a jolt.
    private var surge: Float = 0, surgeGoal: Float = 0, surgeVel: Float = 0
    private var jaw: Float = 0
    // Beat glow: `kick` jumps on a beat, `pulse` follows it smoothly.
    private var kick: Float = 0
    private var pulse: Float = 0
    // A band of light sweeping up the flower and the dragons after each beat.
    private var waveStart: Float = -10
    private var waveStrength: Float = 0
    private var spinRate: Float = 1
    /// Build the first flower from rising particles, then fly the dragons in (off for stills).
    public var playsIntro = true
    private var introDone = false
    private struct Intro {
        let start: Float, duration: Float, low: Float, high: Float
        let particles: BootParticles
        func front(_ t: Float) -> Float {
            let x = min(max((t - start) / duration, 0), 1)
            return low + (high - low) * x * x * (3 - 2 * x)
        }
    }
    private var intro: Intro?
    private var deferred: (Built, Bool)?
    /// While the app's launch splash shows, the first flower waits here.
    private var introHeld = false
    private var heldFirst: (Built, Bool)?
    private var bgNow: [SIMD3<Float>] = Array(repeating: .zero, count: 2)
    private var bgTarget: [SIMD3<Float>] = Array(repeating: .zero, count: 2)

    // Commands from other threads, run at the start of the next frame.
    private let lock = NSLock()
    private var pending: [() -> Void] = []
    // Flower building happens here, one at a time.
    private let builder = DispatchQueue(label: "inkbloom.build", qos: .userInitiated)
    private var buildToken = 0
    private var cachedTitle = ""
    private var cachedWords: CGImage?

    /// Where the flower stands. Off to the right leaves room for the lyrics on the left.
    public var focus = SIMD3<Float>(1.2, 0.3, 0) { didSet { placeFocus() } }

    private func placeFocus() {
        holder.simdPosition = focus
        if let f = flower { let c = clearance(for: f); dragons.forEach { $0.targetClearance = c } }
    }

    /// The space the dragons must leave round this flower, from its measured shape.
    private func clearance(for f: FlowerNode) -> Clearance {
        var c = Clearance()
        let sc = holder.simdScale.x
        let base = holder.simdPosition
        c.centre = base
        for b in 0..<Clearance.bins {
            let yL = (Clearance.y(ofBin: b) - base.y) / sc
            var r: Float = 0
            var d: Float = -0.24
            while d <= 0.3 { r = max(r, f.profile.at(yL + d)); d += 0.04 }
            c.radius[b] = max(r * sc + 0.48, 0.9)         // room for the body, spikes and the snarling head
        }
        c.smoothOut()
        c.high = min(base.y + f.profile.top * sc + 0.3, 1.95)
        c.low = -1.55
        return c
    }

    public init() {
        scene.background.contents = NSColor.black
        setupCamera()
        setupLights()
        setupBackdrop()
        holder.simdScale = SIMD3(repeating: 1.45)
        scene.rootNode.addChildNode(holder)
        scene.rootNode.addChildNode(fallLayer)
        for i in 0..<3 {
            let d = DragonNode(index: i)
            d.isHidden = true                          // they appear with the first flower
            scene.rootNode.addChildNode(d)
            dragons.append(d)
            let f = SCNNode()
            f.name = "flames \(i)"
            f.renderingOrder = LittleBloom.fireOrder       // over whatever it burns in front of
            scene.rootNode.addChildNode(f)
            flames.append(f)
        }
        placeFocus()
        for d in dragons { d.update(time: 0, dt: 0, surge: 0, jawOpen: 0) }
        setBackdrop(palette: Palette.fallback(seed: 42), immediately: true)
    }

    private func setupCamera() {
        let cam = SCNCamera()
        cam.fieldOfView = 36
        cam.zNear = 0.1
        cam.zFar = 80
        cam.wantsHDR = true
        cam.bloomIntensity = Self.bloomBase           // every word glows
        cam.bloomThreshold = 0.5
        cam.bloomBlurRadius = Self.haloWidth * viewHeight
        cam.bloomIterationCount = 5                   // a tight glow, then wider and softer ones round it
        cam.bloomIterationSpread = 0.5
        cam.vignettingIntensity = 0.35
        cam.vignettingPower = 0.8
        cam.wantsExposureAdaptation = false
        cam.exposureOffset = 0
        cameraNode.camera = cam
        cameraNode.simdPosition = SIMD3(0, 0.55, 7.4)
        cameraNode.simdLook(at: SIMD3(0, 0.15, 0))
        scene.rootNode.addChildNode(cameraNode)
    }

    private func setupLights() {
        // The flower glows by itself; these light the dragons.
        scene.lightingEnvironment.contents = Self.environmentImage()
        scene.lightingEnvironment.intensity = 0.6

        let ambient = SCNLight(); ambient.type = .ambient; ambient.intensity = 110
        let an = SCNNode(); an.light = ambient; scene.rootNode.addChildNode(an)

        let key = SCNLight(); key.type = .directional; key.intensity = 950
        key.color = NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1)
        let kn = SCNNode(); kn.light = key
        kn.simdPosition = SIMD3(-3, 5, 6); kn.simdLook(at: .zero)
        scene.rootNode.addChildNode(kn)

        let rimLight = SCNLight(); rimLight.type = .directional; rimLight.intensity = 700
        rim.light = rimLight
        rim.simdPosition = SIMD3(2.5, 3, -5); rim.simdLook(at: .zero)
        scene.rootNode.addChildNode(rim)
    }

    static func environmentImage() -> CGImage {
        let w = 256, h = 128
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
            CGColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 1),
            CGColor(srgbRed: 0.35, green: 0.35, blue: 0.38, alpha: 1),
            CGColor(srgbRed: 0.95, green: 0.93, blue: 0.9, alpha: 1)] as CFArray,
                           locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        return ctx.makeImage()!
    }

    // MARK: Backdrop

    /// A moving gradient in the album's two main colours, drawn by the GPU behind everything (so the
    /// window needs no see-through compositing). It lives with the music: the colours flow faster on
    /// each beat, the light round the flower swells, and the first beat of every bar sends a ripple
    /// out from the flower.
    private func setupBackdrop() {
        let plane = SCNPlane(width: 400, height: 220)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSImage(size: NSSize(width: 2, height: 2), flipped: false) { r in
            NSColor.white.setFill(); r.fill(); return true
        }
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = false
        for k in ["beat", "heading", "flow", "ring", "ripple"] { m.setValue(NSNumber(value: 0), forKey: k) }
        m.setValue(NSValue(point: .zero), forKey: "focus")
        // p: position in half view heights from the middle (the view is ±1 high).
        // The two colours swirl round each other like slow smoke (a few warped waves); the swirl's
        // direction is tied to the way the camera faces, so flying with a dragon the colours sweep
        // round you like a sky. A pool of light sits behind the flower; the edges fall away; a fine
        // grain keeps the gradient from banding.
        m.shaderModifiers = [.fragment: """
        #pragma arguments
        float3 c0;
        float3 c1;
        float beat;
        float heading;
        float2 focus;
        float flow;
        float ring;
        float ripple;
        #pragma body
        float2 uv = _surface.diffuseTexcoord;
        float2 p = float2((uv.x - 0.5) * 24.6, (0.5 - uv.y) * 13.54);
        float f = flow;
        float az = heading + p.x * 0.55;
        float2 q = p * 0.8;
        float w1 = sin(q.x * 1.1 + f * 0.83 + 1.7 * sin(q.y * 0.9 - f * 0.51 + heading));
        float w2 = sin(q.y * 1.35 - f * 0.67 + 1.4 * sin(q.x * 0.75 + f * 0.43));
        float g = 0.5 + 0.26 * sin(az + 0.9 * sin(f * 0.19)) + 0.26 * w1 * w2 + 0.12 * w1 - 0.12 * p.y;
        g = smoothstep(0.0, 1.0, clamp(g, 0.0, 1.0));
        float3 a = sqrt(max(c0, float3(0.0)));
        float3 b = sqrt(max(c1, float3(0.0)));
        float3 col = mix(a, b, g);                                        // mixed as the eye sees it
        col *= col;
        float2 d = (p - focus) * float2(0.75, 1.0);
        float r = length(d);
        col *= 0.72 + (0.62 + 0.4 * beat) * exp(-r * r * 0.9);           // light behind the flower
        float front = 0.3 + ring * 2.6;
        float width = 0.22 + ring * 0.45;
        float dr = (r - front) / width;                                  // squared by hand: Metal leaves a negative number to a power undefined
        float wave = exp(-dr * dr) * ripple * max(0.0, 1.0 - ring / 1.2);
        col *= 1.0 + 0.35 * wave;                                        // the bar's ripple
        col *= 0.5 + 0.5 * (1.0 - smoothstep(0.25, 1.8, length(p * float2(0.62, 1.0))));   // edges in order
        col *= 1.0 + 0.32 * beat;
        uint2 qq = uint2(int2(floor(uv * float2(30000.0, 16500.0))) + 65536);
        uint h = (qq.x * 1597334677u) ^ (qq.y * 3812015801u);
        h = (h ^ (h >> 16u)) * 2246822519u;
        h ^= h >> 13u;
        float n = (float(h & 65535u) + float(h >> 16u)) / 65535.0 - 1.0;  // triangular, -1 … 1
        col += n * 0.0086 * pow(max(col, float3(1e-4)), float3(0.545));    // about one 8-bit step
        _output.color = float4(max(col, float3(0.0)), 1.0);
        """]
        plane.materials = [m]
        backdrop.geometry = plane
        backdrop.renderingOrder = -1000
        backdrop.castsShadow = false
        backdrop.simdPosition = SIMD3(0, 0, -50)
        cameraNode.addChildNode(backdrop)
    }

    private static func linear(_ c: RGB) -> SIMD3<Float> {
        SIMD3(pow(c.r, 2.2), pow(c.g, 2.2), pow(c.b, 2.2))
    }

    /// The backdrop's two colours: the album's two most dominant ones, made rich and vivid but kept
    /// darker than the glowing words, which stay the brightest thing. The first is the cover's main colour. The second is the next one
    /// that really differs from it; on a black, white or grey cover, that is its strongest real colour
    /// if it has one (a red sticker on a white sleeve), since a shade of the same grey would not
    /// show. Each keeps its true hue and saturation: nothing appears that isn't on the cover.
    static func backdropColors(_ palette: [RGB]) -> [RGB] {
        let pal = palette.isEmpty ? Palette.fallback(seed: 1) : palette
        func dist(_ a: RGB, _ b: RGB) -> Float { simd_distance(SIMD3(a.r, a.g, a.b), SIMD3(b.r, b.g, b.b)) }
        func chromatic(_ c: RGB) -> Bool { c.hsb.s >= 0.3 && c.hsb.b >= 0.2 }
        let first = pal[0]
        let different = pal.dropFirst().filter { dist($0, first) > 0.3 }
        let second: RGB
        if !chromatic(first), let colour = different.first(where: chromatic) {
            second = colour
        } else if let next = different.first {
            second = next
        } else {
            // A one-colour cover: the gradient runs from that colour into a deeper shade of it.
            let (h, s, b) = first.hsb
            second = .hsb(h, s, b * 0.45)
        }
        func vivid(_ c: RGB, _ v: Float) -> RGB {
            let (h, s, b) = c.hsb
            let depth = smoothstep(0.02, 0.9, b)                     // a black cover stays near black
            if s < 0.12 { return .hsb(h, s, v * 0.55 * (0.32 + 0.68 * depth)) }  // greys stay quiet
            return .hsb(h, min(max(s * 1.3 + 0.15, 0.62), 1), v * (0.5 + 0.5 * depth))  // pastels turn rich
        }
        return [vivid(first, 0.3), vivid(second, 0.36)]
    }

    private func setBackdrop(palette: [RGB], immediately: Bool) {
        bgTarget = Self.backdropColors(palette).map(Self.linear)
        if immediately { bgNow = bgTarget; applyBackdrop() }
    }

    private var backdropHeading: Float = 0
    private var backdropFocus = SIMD2<Float>(0.4, 0.2)

    private func applyBackdrop(beat: Float = 0) {
        guard let m = backdrop.geometry?.firstMaterial else { return }
        m.setValue(NSNumber(value: beat), forKey: "beat")
        m.setValue(NSNumber(value: flow), forKey: "flow")
        m.setValue(NSNumber(value: min(time - lastBar, 5)), forKey: "ring")
        m.setValue(NSNumber(value: ripple), forKey: "ripple")
        m.setValue(NSNumber(value: backdropHeading), forKey: "heading")
        m.setValue(NSValue(point: NSPoint(x: CGFloat(backdropFocus.x), y: CGFloat(backdropFocus.y))), forKey: "focus")
        for (i, c) in bgNow.enumerated() {
            m.setValue(SCNVector3(CGFloat(c.x), CGFloat(c.y), CGFloat(c.z)), forKey: "c\(i)")
        }
    }

    // MARK: Commands (any thread)

    private func enqueue(_ f: @escaping () -> Void) {
        lock.lock(); pending.append(f); lock.unlock()
    }

    private func drain() {
        lock.lock(); let q = pending; pending.removeAll(); lock.unlock()
        for f in q { f() }
    }

    /// A beat by hand (previews and tests): every 4th is the first of a bar.
    public func beat(strength: Float = 1) {
        enqueue { [weak self] in
            guard let self else { return }
            self.applyBeat(strength, bar: self.manualBeats % 4 == 0)
            self.manualBeats += 1
        }
    }
    /// The burst, now (to preview it). The song's own, in its last second, still comes.
    public func drop() { enqueue { [weak self] in self?.applyBurst() } }

    /// Grow a new flower for this title (built now, on the calling thread). For offline rendering.
    public func show(genome: FlowerGenome, palette: [RGB]) {
        let built = builder.sync { build(genome: genome, palette: palette, dragons: true) }
        enqueue { [weak self] in self?.install(built, regrow: true) }
    }

    /// Grow a new flower for this title, built in the background. `regrow: false` recolours in place.
    public func showAsync(genome: FlowerGenome, palette: [RGB], regrow: Bool) {
        lock.lock(); buildToken += 1; let token = buildToken; if regrow { regrowWanted = true }; lock.unlock()
        builder.async { [weak self] in
            guard let self else { return }
            // Only the newest request is built; a regrow asked for by one skipped over still happens.
            self.lock.lock()
            let stale = token != self.buildToken, regrow = self.regrowWanted
            if !stale { self.regrowWanted = false }
            self.lock.unlock()
            if stale { return }
            let built = self.build(genome: genome, palette: palette, dragons: true)
            self.enqueue { [weak self] in self?.install(built, regrow: regrow) }
        }
    }
    /// A new song asked for its flower to grow in (guarded by `lock`).
    private var regrowWanted = false

    private struct Built {
        let flower: FlowerNode
        let dragons: [DragonNode]?
        let palette: [RGB]
        let colors: FlowerColors
        let sheet: (CGImage, Int)
    }

    /// Heavy work, off the render thread: the title's word texture, the flower and the dragons.
    private func build(genome: FlowerGenome, palette: [RGB], dragons wantDragons: Bool) -> Built {
        let title = genome.title.isEmpty ? "Vesper" : genome.title
        var newDragons: [DragonNode]?
        let words: CGImage
        if let w = cachedWords, cachedTitle == title {
            words = w
        } else {
            words = WordTexture.glowWords(title: title, seed: genome.seed)
            cachedWords = words; cachedTitle = title
            if wantDragons {
                let dw = DragonWords(title: title)
                newDragons = (0..<3).map { i in
                    let d = DragonNode(index: i)
                    d.setWords(i == 0 ? dw : DragonWords(copying: dw))
                    return d
                }
            }
        }
        let colors = FlowerColors(palette: palette)
        let f = FlowerNode(genome: genome, colors: colors, words: words)
        return Built(flower: f, dragons: newDragons, palette: palette, colors: colors, sheet: Letters3D.sheet(title))
    }

    /// Swap the new flower (and dragons) in. Runs on the render thread.
    private func install(_ b: Built, regrow: Bool) {
        // While the first flower is still forming, hold the next one back until it is done.
        if intro != nil { deferred = Self.newer(b, regrow, than: deferred); return }
        // The splash is still up: keep the newest flower ready, and tint the backdrop behind the glass.
        if introHeld, flower == nil {
            heldFirst = Self.newer(b, regrow, than: heldFirst)
            setBackdrop(palette: b.palette, immediately: false)
            return
        }
        let first = flower == nil
        setBackdrop(palette: b.palette, immediately: false)
        rim.light?.color = b.colors.glow.mix(RGB(1, 1, 1), 0.35).nsColor
        if let nd = b.dragons {
            finale.removeAll()                      // a new song: the old one's fire is over
            for (i, d) in nd.enumerated() where i < dragons.count {
                d.continueFrom(dragons[i])
                d.fade = dragons[i].fade
                d.update(time: time, dt: 0, surge: surge, jawOpen: jaw)
                scene.rootNode.replaceChildNode(dragons[i], with: d)
                dragons[i] = d
            }
        }
        if regrow || flower == nil {
            if let old = flower { outgoing.append((old, 1)) }
            b.flower.simdScale = SIMD3(repeating: 0.001)
            holder.addChildNode(b.flower)
            grow = 0
        } else if let old = flower {
            b.flower.simdScale = old.simdScale
            b.flower.adoptState(from: old)
            holder.replaceChildNode(old, with: b.flower)
        }
        flower = b.flower
        let c = clearance(for: b.flower)
        for d in dragons {
            d.targetClearance = c
            if first { d.clearance = c }
        }
        if first {
            if playsIntro && !introDone { startIntro(b) } else { dragons.forEach { $0.isHidden = false } }
        }
    }

    /// A newer build takes the place of one still waiting to go in. Only the first build of a title
    /// makes its dragons (a recolour reuses them), so it keeps the waiting one's dragons if it has none,
    /// and still regrows if either asked to.
    private static func newer(_ b: Built, _ regrow: Bool, than waiting: (Built, Bool)?) -> (Built, Bool) {
        guard let (old, oldRegrow) = waiting else { return (b, regrow) }
        let dragons = b.dragons ?? old.dragons
        return (Built(flower: b.flower, dragons: dragons, palette: b.palette, colors: b.colors, sheet: b.sheet),
                regrow || oldRegrow)
    }

    // MARK: Launch

    /// Hold the first flower back (the app's launch splash is showing) until `beginIntro()`.
    public func holdIntro() { enqueue { [weak self] in self?.introHeld = true } }

    /// Let the first flower form now, from its rising particles.
    public func beginIntro() {
        enqueue { [weak self] in
            guard let self else { return }
            self.introHeld = false
            if let (b, regrow) = self.heldFirst {
                self.heldFirst = nil
                self.install(b, regrow: regrow)
            }
        }
    }

    /// The first flower builds itself from letters rising from the bottom of the screen; then the
    /// three dragons fly in from different edges and settle into their orbits.
    private func startIntro(_ b: Built) {
        introDone = true
        let f = b.flower
        f.openFully()
        grow = 1
        spin = 0
        spinRate = 0
        f.simdScale = SIMD3(repeating: 1)
        f.animate(time: time, dt: 0, spin: 0)
        let sc = holder.simdScale.x, base = holder.simdPosition.y
        let start = time + 0.35, duration: Float = 3.8
        let low: Float = -2.7, high = base + f.profile.top * sc + 0.35
        let front: (Float) -> Float = { t in
            let x = min(max((t - start) / duration, 0), 1)
            return low + (high - low) * x * x * (3 - 2 * x)
        }
        // A tile at world height y appears once the front is ~0.14 above it: land the particle then.
        let arrival: (Float) -> Float = { yL in
            let want = min(max(base + yL * sc + 0.14, low), high)
            var a = start, z = start + duration
            for _ in 0..<24 { let m = (a + z) / 2; if front(m) < want { a = m } else { z = m } }
            return (a + z) / 2
        }
        let particles = BootParticles(cloud: f.cloud, sheet: b.sheet.0, frames: b.sheet.1,
                                      toWorld: f.simdWorldTransform, arrival: arrival,
                                      seed: UInt64(Date().timeIntervalSince1970 * 1000))
        scene.rootNode.addChildNode(particles)
        intro = Intro(start: start, duration: duration, low: low, high: high, particles: particles)
        f.setGlow(pulse: 0, reveal: low)

        // Dragons: spread round the flower at a random turn, each flying in from the screen edge
        // on its own side (or from a corner when it arrives in front of or behind the flower).
        var rng = SplitMix64(seed: UInt64(Date().timeIntervalSince1970 * 7919) ^ 0xD7A6)
        let turn = rng.range(0, 2 * .pi)
        for (i, d) in dragons.enumerated() {
            d.setAngle(turn + Float(i) * 2 * .pi / 3)
            let delay = 2.3 + 0.7 * Float(i), dur: Float = 3.2
            let arrive = d.orbitPoint(after: delay + dur)
            let rel = arrive.x - holder.simdPosition.x
            let out = simd_normalize(SIMD3(rel, 0, arrive.z - holder.simdPosition.z) + SIMD3(0, 0, 1e-4))
            var from: SIMD3<Float>
            if rel < -0.5 {
                from = SIMD3(-6.8, arrive.y + rng.range(-1.2, 1.2), rng.range(-0.5, 1.6))
            } else if rel > 0.5 {
                from = SIMD3(6.8, arrive.y + rng.range(-1.2, 1.2), rng.range(-0.5, 1.6))
            } else {
                // Arriving in front of or behind the flower: sweep in from a top or bottom corner,
                // passing in front of it rather than dropping straight down over the bloom.
                let top = rng.next() % 2 == 0, left = rng.next() % 2 == 0
                from = SIMD3(left ? -6.8 : 6.8, arrive.y + (top ? 3.4 : -3.0), max(arrive.z, 0) + 1.4 + out.z)
            }
            d.isHidden = true
            d.flyIn(from: from, start: time + delay, duration: dur)
        }
    }

    // MARK: Music

    /// How brightly everything glows: the camera's bloom, and how much more on the beat.
    static let bloomBase: CGFloat = 2.3, bloomBeat: CGFloat = 1.8
    /// How wide the glow's softest layer starts, as a share of the view's height. The camera counts in pixels, so
    /// a fixed number made a wide glow in a small window and a thin outline on a full Retina screen.
    static let haloWidth: CGFloat = 1 / 75
    private var viewHeight: CGFloat = 1800
    /// Tell the scene how many pixels high it is drawn (any thread), so its glow looks the same on every screen.
    public func setViewHeight(_ pixels: CGFloat) {
        enqueue { [weak self] in
            guard let self, pixels > 1 else { return }
            self.viewHeight = pixels
            self.cameraNode.camera?.bloomBlurRadius = Self.haloWidth * pixels
        }
    }
    /// The dragons take this much of the beat, so that the wider halo is the flower's.
    static let dragonBeat: Float = 0.8
    /// How much brighter the words themselves get on a beat, and how much of that even the softest beat has.
    static let beatGain: Float = 1.35, softestBeat: Float = 0.42
    /// How hard a beat of this strength (0…1) lights everything up.
    static func kick(_ strength: Float) -> Float { softestBeat + (1 - softestBeat) * min(max(strength, 0), 1) }
    /// How the glow follows a beat: it swells towards the beat's kick, per second (a quick swell when
    /// the beats are sure, a soft one when they are a guess), while the kick fades.
    private var glowRise: Float { 12 + 18 * sure }
    static let kickFade: Float = 3

    /// The song's beats, played against its clock.
    private var rhythm: Rhythm?
    /// The next beat still to come (beats past the end of the list carry on evenly).
    private var nextBeat = 0
    private var topStrength: Float = 0.8
    /// 0…1 how sure the beats are: unsure ones swell in more softly.
    private var sure: Float = 0.5
    /// The background's colours flow on with time, faster with the beat; a ripple runs out from the
    /// flower on the first beat of each bar.
    private var flow: Float = 0
    private var lastBar: Float = -10, ripple: Float = 0
    private var manualBeats = 0
    private var lastSongAt: Double = 0
    /// The ending: each dragon in turn breathes fire, then all three together.
    static let finaleLead: Double = 6.5
    private var finaleDone = false
    /// The burst comes as the song's last second begins, and nowhere else.
    static let burstLead: Double = 1
    private var burstDone = false
    private var finale: [(at: Float, dragon: Int?)] = []
    /// Counts, for the tests.
    private(set) var beatsPlayed = 0, burstsPlayed = 0, firesBreathed = 0
    /// Where the song is and how brightly everything glows on the beat, for the tests.
    var glowForTests: (at: Double, glow: Float) { (songAt, pulse) }

    public func setRhythm(_ r: Rhythm?) {
        enqueue { [weak self] in
            guard let self else { return }
            self.rhythm = r
            self.sure = r?.sure ?? 0.5
            self.topStrength = r?.strengths.max() ?? 0.8
            self.findPlace()
        }
    }

    /// Play the ending now (to preview it). The song's own ending still comes.
    public func playFinale() { enqueue { [weak self] in self?.startFinale(preview: true) } }

    private func beatTime(_ i: Int, _ r: Rhythm) -> Double {
        guard let last = r.beats.last else { return .infinity }
        return i < r.beats.count ? r.beats[i] : last + Double(i - r.beats.count + 1) * r.period
    }

    /// Where in the beats the song is now: after a new song, a new rhythm or a jump.
    private func findPlace() {
        if songAt < songLength - Self.finaleLead - 1 { finaleDone = false }
        if songAt < songLength - Self.burstLead - 1 { burstDone = false }
        lastSongAt = songAt
        guard let r = rhythm, let last = r.beats.last else { return }
        if songAt >= last {
            nextBeat = r.beats.count + Int(((songAt - last) / r.period).rounded(.down))
        } else {
            var lo = 0, hi = r.beats.count - 1
            while lo < hi { let m = (lo + hi) / 2; if r.beats[m] > songAt { hi = m } else { lo = m + 1 } }
            nextBeat = lo
        }
    }

    /// How long after a kick up to `k` the glow, swelling from where it is now, is at its brightest,
    /// frame by frame at `dt` (the swell meets the fading kick). A beat's kick comes that much early,
    /// so the brightest moment is the beat itself.
    private func glowPeak(kick k: Float, dt: Float) -> Double {
        guard dt > 0 else { return 0 }
        let rise = min(dt * glowRise, 1), fade = min(dt * Self.kickFade, 1)
        var p = pulse + (k - pulse) * rise, kick = k * (1 - fade), frames = 0
        while frames < 30 {
            let next = p + (kick - p) * rise
            if next <= p { break }
            p = next; kick *= 1 - fade; frames += 1
        }
        return Double(frames) * Double(dt)
    }

    /// Whatever beats, the burst and the ending fall between the last frame and this one.
    private func playRhythm(_ dt: Float) {
        let prev = lastSongAt, now = songAt
        lastSongAt = now
        guard songRunning else { return }
        if now < prev {                                   // eased back a hair: wait for the beat to come round
            if prev - now > 0.5 { findPlace() }
            return
        }
        if now - prev > 0.5 { findPlace(); return }       // a jump ahead: no burst of beats
        if let r = rhythm {
            // Early by as long as the glow takes to swell, so it is brightest on the beat (to the
            // nearest frame), not after it.
            while true {
                let i = nextBeat, at = beatTime(i, r)
                let st = i < r.strengths.count ? r.strengths[i] : topStrength * Rhythm.accent(i, downbeat: r.downbeat)
                let lead = glowPeak(kick: min(1, max(kick, Self.kick(st))), dt: dt)
                guard at <= now + lead + Double(dt) / 2 else { break }
                nextBeat += 1
                guard now - at < 0.2 else { continue }
                applyBeat(st, bar: ((i - r.downbeat) % 4 + 4) % 4 == 0)
            }
        }
        let end = songLength - Self.finaleLead
        if songLength > 20, !finaleDone, prev < end, now >= end { startFinale() }
        let last = songLength - Self.burstLead
        if songLength > 2, !burstDone, prev < last, now >= last { burstDone = true; applyBurst() }
    }

    private func applyBeat(_ strength: Float, bar: Bool) {
        beatsPlayed += 1
        let st = min(max(strength, 0), 1)
        kick = min(1, max(kick, Self.kick(st)))             // every beat: a glow
        if bar {                                            // once a bar: light sweeps up, a ripple spreads
            waveStart = time
            waveStrength = 0.6 + 0.4 * st
            lastBar = time
            ripple = 0.55 + 0.45 * st
            dragons.forEach { $0.sendLight(0.5 + 0.7 * st) }
        }
    }

    /// The burst: everything glows its brightest, a strong band of light sweeps up, a big ripple
    /// spreads, and the dragons surge.
    private func applyBurst() {
        burstsPlayed += 1
        kick = 1
        waveStart = time
        waveStrength = 1.3
        lastBar = time
        ripple = 1.4
        dragons.forEach { $0.sendLight(1.6) }
        guard intro == nil else { return }
        surgeGoal = 1
    }

    private func startFinale(preview: Bool = false) {
        guard intro == nil, flower != nil else { return }
        if !preview { finaleDone = true }
        finale = [(time, 0), (time + 0.7, 1), (time + 1.4, 2), (time + 3.3, nil)]
    }

    private func breatheFire(_ dragon: Int?) {
        firesBreathed += 1
        jaw = 1
        if let i = dragon, i < dragons.count {
            breathe(i)
        } else {
            for i in dragons.indices { breathe(i) }
            surgeGoal = max(surgeGoal, 0.6)
            kick = 1
        }
    }

    private func breathe(_ i: Int) {
        guard i < flames.count else { return }
        followMouths()
        for p in dragons[i].fire() {
            flames[i].addParticleSystem(p)
            burning.append((i, p, time + Self.flameLife))
        }
    }

    /// Each breath's fire, and when its last flame has died (it emits for 1.3 s; a flame lives at most
    /// 1.3 s more). Then it is taken off its fire node, so finished fires never pile up.
    private var burning: [(node: Int, fire: SCNParticleSystem, out: Float)] = []
    static let flameLife: Float = 3.2
    private func clearSpentFlames() {
        guard burning.contains(where: { $0.out <= time }) else { return }
        burning = burning.filter { b in
            guard b.out <= time else { return true }
            flames[b.node].removeParticleSystem(b.fire)
            return false
        }
    }

    /// Keep each fire at its dragon's mouth (and hidden with it).
    private func followMouths() {
        for (i, d) in dragons.enumerated() where i < flames.count {
            flames[i].simdWorldTransform = d.mouthWorld
            if flames[i].isHidden != d.isHidden { flames[i].isHidden = d.isHidden }
        }
    }

    // MARK: Petals: they fall one by one through the song, the last one landing as it ends

    /// The song's clock, kept by the scene so it advances smoothly with the frames. Set from the
    /// player; small differences are ignored, real jumps (seeking) are followed.
    private var songAt: Double = 0, songLength: Double = 0, songRunning = false, songKnown = false
    private var lastShed: Float = -10
    /// How long a petal takes from leaving the flower to being gone.
    static let petalFall: Double = 10

    public func setSongClock(position: Double, playing: Bool, duration: Double) {
        let sent = CACurrentMediaTime()
        enqueue { [weak self] in
            guard let self else { return }
            // Where the song is now (it went on while this waited for the frame).
            let now = playing ? position + (CACurrentMediaTime() - sent) : position
            let error = now - self.songAt
            self.songLength = duration
            self.songRunning = playing
            if !self.songKnown || !playing || abs(error) > 0.5 {
                self.songAt = now                       // a new song, a pause or a seek: jump there
                self.songKnown = true
                self.findPlace()
            } else {
                self.songAt += error * 0.35             // the beats depend on it: ease onto the player
            }
        }
    }

    /// When the k-th of n petals leaves the flower: evenly through the song, from a little after the
    /// start until one fall before the end.
    static func petalTime(_ k: Int, of n: Int, length: Double) -> Double {
        let d = length > 1 ? length : 210              // not known: a typical song
        var start = min(max(d * 0.12, 8), 30), end = d - petalFall
        if end < start + 2 { start = d * 0.1; end = max(d - petalFall * 0.6, start + 1) }
        return n <= 1 ? end : start + (end - start) * Double(k) / Double(n - 1)
    }

    /// How far the bud beside the flower has opened by then (0 … 1): it starts as the first petal falls, and is
    /// wide open while the last one is still on its way down.
    static func budOpening(at t: Double, petals n: Int, length: Double) -> Float {
        let from = petalTime(0, of: n, length: length), to = petalTime(n - 1, of: n, length: length) + petalFall * 0.5
        return Float(min(max((t - from) / max(to - from, 1), 0), 1))
    }

    private func openBud(_ dt: Float) {
        guard songKnown, let f = flower, intro == nil, grow >= 1, !f.petals.isEmpty else { return }
        f.bud.open(towards: Self.budOpening(at: songAt, petals: f.petals.count, length: songLength), dt: dt)
    }

    private func schedulePetals(_ dt: Float) {
        guard songKnown, let f = flower, intro == nil else { return }
        let n = f.petals.count
        guard n > 0 else { return }
        let fallen = f.petals.reduce(0) { $0 + ($1.shed ? 1 : 0) }
        let due = (0..<n).reduce(0) { $0 + (Self.petalTime($1, of: n, length: songLength) <= songAt ? 1 : 0) }
        // Gone back in the song (or it started again): a fresh set grows, then falls as it is due.
        let dueEarlier = (0..<n).reduce(0) { $0 + (Self.petalTime($1, of: n, length: songLength) <= songAt + 3 ? 1 : 0) }
        if fallen > dueEarlier { f.regrowAll(); return }
        // One at a time; after skipping ahead they come down in a quick cascade.
        if fallen < due, time - lastShed > 0.45, grow >= 1, let p = f.shedNext() {
            lastShed = time
            WordTexture.makeIndependent(p)
            fallLayer.addChildNode(p)
            var rng = SplitMix64(seed: UInt64(time * 1000) ^ 0xFA11)
            // Each petal drifts down at the pace that takes it from the bloom to below the flower
            // in one fall, however tall the flower is.
            let drop = p.simdPosition.y - (groundY - 0.5)
            let sink = min(max(drop / Float(Self.petalFall - 1.6), 0.18), 0.9)
            falling.append(Falling(node: p, vel: SIMD3(rng.range(-0.2, 0.2), rng.range(0.04, 0.16), rng.range(0.0, 0.25)),
                                   spin: SIMD3(rng.range(-1.0, 1.0), rng.range(-0.7, 0.7), rng.range(-1.2, 1.2)),
                                   age: 0, phase: rng.range(0, 6), fade: 1, sink: sink))
        }
    }

    var fallLayerForTests: SCNNode { fallLayer }
    /// For pictures: the flower as it is that far through the song's petals, without the dragons. Gives where
    /// its bud is and which way that faces.
    public func previewBud(_ share: Float) -> (at: SIMD3<Float>, out: SIMD3<Float>) {
        guard let f = flower else { return (.zero, SIMD3(0, 0, 1)) }
        dragons.forEach { $0.isHidden = true }
        for (i, p) in f.petals.enumerated() { p.shed = Float(i) < share * Float(f.petals.count); p.node.isHidden = p.shed }
        f.bud.shape(share)
        return (f.simdConvertPosition(f.bud.site.tip, to: nil), simd_normalize(f.simdConvertVector(f.bud.site.out, to: nil)))
    }

    private struct Falling { let node: SCNNode; var vel, spin: SIMD3<Float>; var age, phase, fade: Float; let sink: Float }

    /// The lowest point of the flower, in the world: petals fade away as they sink past it.
    private var groundY: Float {
        guard let f = flower else { return -2 }
        let low = f.profile.radius.indices.first { f.profile.radius[$0] > 0 }
            .map { FlowerNode.Profile.minY + (FlowerNode.Profile.maxY - FlowerNode.Profile.minY) * Float($0) / Float(FlowerNode.Profile.bins - 1) } ?? -2
        return holder.simdPosition.y + low * holder.simdScale.y
    }

    private func updateFalling(_ dt: Float, glow: Float) {
        guard !falling.isEmpty else { return }
        let ground = groundY, eye = cameraNode.simdWorldPosition
        let pulse = NSNumber(value: glow * 0.8)
        falling = falling.compactMap { item in
            var p = item
            p.age += dt
            p.vel.y = max(p.vel.y - p.sink * 0.9 * dt, -p.sink)         // drifts down like a real petal
            let flutter = SIMD3<Float>(sin(p.age * 1.7 + p.phase) * 0.22, 0, cos(p.age * 1.3 + p.phase) * 0.13)
            p.node.simdPosition += (p.vel + flutter) * dt
            p.node.simdEulerAngles += p.spin * dt * (0.6 + 0.4 * sin(p.age * 2.0 + p.phase))
            let y = p.node.simdPosition.y
            // It sinks out of sight gently below the flower, and never fills the view as it passes the camera.
            let low = smoothstep(ground - 0.5, ground + 0.9, y)
            let near = smoothstep(0.3, 0.85, simd_distance(p.node.simdPosition, eye))
            // …and is always gone within one fall, so the last one has faded as the song ends.
            let life = 1 - smoothstep(Float(Self.petalFall) - 1.4, Float(Self.petalFall) - 0.1, p.age)
            let fade = low * near * life
            if y < ground - 0.5 || life <= 0 { p.node.removeFromParentNode(); return nil }
            if abs(fade - p.fade) > 0.002 || (fade == 0) != (p.fade == 0) {
                p.fade = fade
                WordTexture.setFade(p.node, fade)
            }
            p.node.enumerateHierarchy { n, _ in n.geometry?.materials.forEach { $0.setValue(pulse, forKey: "pulse") } }
            return p
        }
    }

    // MARK: Per frame

    /// Advance everything by `dt` seconds. In the app this runs on the render thread.
    public func tick(dt rawDt: Float, level: Float = 0) {
        drain()
        let dt = min(max(rawDt, 0), 0.05)
        time += dt
        func ease(_ v: inout Float, _ rate: Float) { v -= v * min(dt * rate, 1) }
        ease(&surgeGoal, 0.5)
        let sw: Float = 3.2
        surgeVel += ((surgeGoal - surge) * sw * sw - 2 * sw * surgeVel) * dt
        surge += surgeVel * dt
        ease(&jaw, 1.4)

        // The song's clock, and whatever beats it passes.
        if songKnown && songRunning { songAt += Double(dt) }
        playRhythm(dt)
        finale = finale.filter { f in
            if time >= f.at { breatheFire(f.dragon); return false }
            return true
        }
        clearSpentFlames()

        // The backdrop drifts towards the new album's colours.
        let a = min(dt * 0.9, 1)
        for i in bgNow.indices { bgNow[i] += (bgTarget[i] - bgNow[i]) * a }

        // Beat glow: a quick swell (softer when the beat is a guess), a slower fade. The backdrop and
        // the camera's bloom swell with it.
        pulse += (kick - pulse) * min(dt * glowRise, 1)
        kick -= kick * min(dt * Self.kickFade, 1)
        let glow = pulse * Self.beatGain
        flow = (flow + dt * (0.12 + 0.7 * pulse)).truncatingRemainder(dividingBy: 200 * .pi)   // where every swirl repeats
        applyBackdrop(beat: pulse)
        cameraNode.camera?.bloomIntensity = Self.bloomBase + Self.bloomBeat * CGFloat(pulse)
        // The band of light: from below the screen up past the top of the flower in 0.75 s.
        var wave: Float = 0, waveY: Float = -100
        let wu = (time - waveStart) / 0.75
        if wu >= 0, wu < 1, intro == nil, let f = flower {
            let hi = holder.simdPosition.y + f.profile.top * holder.simdScale.x * f.simdScale.x + 0.6
            waveY = -2.5 + (hi + 2.5) * (1 - (1 - wu) * (1 - wu))
            wave = 0.8 * waveStrength * (1 - wu) * min(1, wu * 10)
        }

        // The flower turns slowly and steadily; nothing jumps.
        spinRate = min(spinRate + dt / 2.5, 1)
        spin = (spin + dt * 0.06 * spinRate).truncatingRemainder(dividingBy: 2 * .pi)
        yaw = (yaw + dt * 0.11).truncatingRemainder(dividingBy: 2 * .pi)
        grow = min(grow + dt / 2.6, 1)
        let g = Self.easeOutCubic(grow)
        if let f = flower {
            f.simdScale = SIMD3(repeating: max(0.25 + 0.75 * g, 0.001))
            f.opacity = CGFloat(min(1, grow * 3))
            f.animate(time: time, dt: dt, spin: spin)
            if let i = intro {
                f.setGlow(pulse: glow, reveal: i.front(time))
                let cam = cameraNode
                let alive = i.particles.update(time: time, toWorld: f.simdWorldTransform,
                                               right: cam.simdWorldRight, up: cam.simdWorldUp)
                if !alive && time > i.start + i.duration + 0.4 {
                    i.particles.removeFromParentNode()
                    f.setGlow(pulse: glow, reveal: WordTexture.revealAll)
                    intro = nil
                    if let (b, r) = deferred { deferred = nil; install(b, regrow: r) }
                }
            } else {
                f.setGlow(pulse: glow, reveal: WordTexture.revealAll, wave: wave, waveY: waveY)
            }
        }
        outgoing = outgoing.compactMap { item in
            let t = item.t - dt / 1.2
            if t <= 0 { item.node.removeFromParentNode(); return nil }
            item.node.simdScale = SIMD3(repeating: 0.6 + 0.4 * Self.easeOutCubic(t))
            WordTexture.setFade(item.node, t * t * (3 - 2 * t))
            item.node.animate(time: time, dt: dt, spin: spin)
            return (item.node, t)
        }
        holder.simdEulerAngles = SIMD3(0.025 * sin(time * 0.31), yaw, 0.03 * sin(time * 0.4))
        schedulePetals(dt)
        openBud(dt)
        updateFalling(dt, glow: glow)

        for d in dragons {
            d.surgeOut = 0.18 * max(surge, 0)
            d.update(time: time, dt: dt, surge: surge, jawOpen: jaw)
        }
        for d in dragons { d.setGlow(pulse: glow * Self.dragonBeat, wave: wave, waveY: waveY) }
        followMouths()
        moveCamera(dt)
        flower?.setDepth(view: cameraNode.simdWorldTransform.inverse)
        let zoomed = distTarget < 0.999 || rider != nil
        lock.lock(); let changed = zoomed != zoomedShown; zoomedShown = zoomed; lock.unlock()
        if changed { DispatchQueue.main.async { [weak self] in self?.onZoomChange?(zoomed) } }
    }

    // MARK: Looking closer (pinch, scroll, drag; double-click to go back)

    private static let homeLook = SIMD3<Float>(0, 0.15, 0)
    /// How close you can get, as a fraction of the normal distance.
    public static let closest: Float = 0.12
    private var lookAt = homeLook, lookTarget = homeLook
    private var dist: Float = 1, distTarget: Float = 1          // 1 is the normal view
    /// Zoomed in on a dragon: the camera keeps it in view as it flies (part = segment, or the head).
    private var follow: (dragon: Int, part: Int, offset: SIMD3<Float>)?

    /// From the look-at point to the camera in the normal view, gently drifting.
    private func baseOffset(_ t: Float) -> SIMD3<Float> {
        SIMD3(0.2 * sin(t * 0.11), 0.55 + 0.08 * sin(t * 0.15), 7.4) - Self.homeLook
    }

    /// Zoom by `factor` (> 1 is closer) towards the point under `ndc` (−1…1 across the view, y up).
    /// If a dragon is under it, the camera follows that dragon.
    public func zoom(by factor: Float, at ndc: SIMD2<Float>, aspect: Float) {
        enqueue { [weak self] in self?.applyZoom(factor, ndc, aspect) }
    }

    /// Slide the view by `ndc` (the scene follows the fingers). Only while zoomed in.
    public func pan(by ndc: SIMD2<Float>, aspect: Float) {
        enqueue { [weak self] in self?.applyPan(ndc, aspect) }
    }

    /// Glide back to the normal view.
    public func resetView() {
        enqueue { [weak self] in
            guard let self else { return }
            self.stopRide()
            self.follow = nil; self.distTarget = 1; self.lookTarget = Self.homeLook
        }
    }

    /// Zoomed in, or riding a dragon.
    public var isZoomed: Bool { lock.lock(); defer { lock.unlock() }; return zoomedShown }
    /// Whether the view is zoomed in or riding, as of the last frame (read from any thread).
    private var zoomedShown = false
    /// Told (on the main thread) when the view leaves the normal one, and when it is on its way back.
    public var onZoomChange: ((Bool) -> Void)?

    // MARK: Tapping: the flower opens the playback controls; a dragon lets you ride with it

    public enum Tapped { case flower, dragon, nothing }

    /// What is under `ndc`. Tapping a dragon also takes the camera into its head. `then` runs on main.
    public func tap(at ndc: SIMD2<Float>, aspect: Float, then: @escaping (Tapped) -> Void) {
        enqueue { [weak self] in
            guard let self else { return }
            var r = Tapped.nothing
            if let (di, _, _) = self.pickDragon(ndc, aspect, skipping: self.rider) {
                self.startRide(di)
                r = .dragon
            } else if self.flowerUnder(ndc, aspect) {
                r = .flower
            }
            DispatchQueue.main.async { then(r) }
        }
    }

    /// Riding: the dragon you fly with (nil when not), and how far the camera has swooped to it (0…1).
    private var rider: Int?
    private var lastRider: Int?
    private var rideT: Float = 0
    /// The riding camera's seat, carried on a spring so the dragon's small sways never shake the view.
    private var ridePos = SIMD3<Float>.zero, rideVel = SIMD3<Float>.zero
    private var rideSeeded = false
    private var rideFov: Float = 36
    /// While riding, the bloom fills this much of half the view's height, and the view is never wider
    /// than this many degrees (beyond that the camera moves back instead of widening).
    static let rideBloomSize: Float = 0.8, rideFovMax: Float = 66
    private var rideBloom: (centre: SIMD3<Float>, radius: Float, amount: Float)?
    public var isRiding: Bool { rider != nil }
    /// Told (on the main thread) when riding starts or stops, so the lyrics can move round the flower.
    public var onRideChange: ((Bool) -> Void)?
    /// What the lyrics need to circle the flower while riding: how far into the ride the camera is
    /// (0…1, eased) and where the bloom is on screen, in units of half the view's height from its
    /// middle (x right, y up): its centre, and how far its petals reach from there sideways, up and
    /// down. Read from any thread.
    public struct RideFrame: Sendable {
        public var amount: Float
        public var centre: SIMD2<Float>
        public var reach: SIMD3<Float>          // sideways, up, down
        public var radius: Float { reach.x }
        public init(amount: Float, centre: SIMD2<Float>, reach: SIMD3<Float>) {
            self.amount = amount; self.centre = centre; self.reach = reach
        }
    }
    public var rideFrame: RideFrame { lock.lock(); defer { lock.unlock() }; return rideShown }
    private var rideShown = RideFrame(amount: 0, centre: .zero, reach: SIMD3(0.45, 0.3, 0.3))

    /// Ride a dragon, as if it had been clicked.
    public func ride(dragon i: Int) {
        enqueue { [weak self] in
            guard let self, i < self.dragons.count, !self.dragons[i].isHidden else { return }
            self.startRide(i)
        }
    }

    private func startRide(_ i: Int) {
        if rider == nil && rideT < 0.01 { rideSeeded = false; rideFov = Float(cameraNode.camera?.fieldOfView ?? 36) }
        if rider == nil { DispatchQueue.main.async { [weak self] in self?.onRideChange?(true) } }
        rider = i
    }

    private func stopRide() {
        guard let r = rider else { return }
        lastRider = r
        rider = nil
        follow = nil; distTarget = 1; lookTarget = Self.homeLook
        DispatchQueue.main.async { [weak self] in self?.onRideChange?(false) }
    }

    /// The bloom's middle and how far its petals reach (world).
    private func bloomWorld(_ f: FlowerNode) -> (centre: SIMD3<Float>, radius: Float) {
        let b = f.bloomFrame
        return (f.simdConvertPosition(b.centre, to: nil), b.radius * holder.simdScale.x * f.simdScale.x)
    }

    /// Is the flower (bloom, stem or leaves) under `ndc`?
    private func flowerUnder(_ ndc: SIMD2<Float>, _ aspect: Float) -> Bool {
        guard let f = flower else { return false }
        let inv = cameraNode.simdWorldTransform.inverse
        let th = tan(Float(cameraNode.camera?.fieldOfView ?? 36) * .pi / 360)
        let m = f.simdWorldTransform
        for pt in f.cloud {
            let c = inv * (m * SIMD4(pt.p, 1))
            guard c.z < -0.05 else { continue }
            let q = SIMD2(c.x / (-c.z * th * aspect), c.y / (-c.z * th))
            if simd_length((q - ndc) * SIMD2(aspect, 1)) < 0.07 { return true }
        }
        return false
    }

    private func viewFrame(_ aspect: Float) -> (right: SIMD3<Float>, up: SIMD3<Float>, halfW: Float, halfH: Float) {
        let off = baseOffset(time) * distTarget
        let fwd = simd_normalize(-off)
        let right = simd_normalize(simd_cross(fwd, SIMD3(0, 1, 0)))
        let up = simd_cross(right, fwd)
        let halfH = simd_length(off) * tan(Float(cameraNode.camera?.fieldOfView ?? 36) * .pi / 360)
        return (right, up, halfH * aspect, halfH)
    }

    private func currentTarget() -> SIMD3<Float> {
        if let fl = follow { return dragons[fl.dragon].part(fl.part) + fl.offset }
        return lookTarget
    }

    /// The dragon part nearest the pointer on screen, if one is close to it.
    private func pickDragon(_ ndc: SIMD2<Float>, _ aspect: Float, skipping: Int? = nil) -> (Int, Int, SIMD3<Float>)? {
        let inv = cameraNode.simdWorldTransform.inverse
        let th = tan(Float(cameraNode.camera?.fieldOfView ?? 36) * .pi / 360)
        var best: (Int, Int, SIMD3<Float>)?
        var bestD: Float = 0.1
        for (di, d) in dragons.enumerated() where !d.isHidden && di != skipping {
            for pi in 0...DragonNode.segmentCount {
                let p = d.part(pi)
                let c = inv * SIMD4(p, 1)
                guard c.z < -0.05 else { continue }
                let q = SIMD2(c.x / (-c.z * th * aspect), c.y / (-c.z * th))
                let dd = simd_length((q - ndc) * SIMD2(aspect, 1))
                if dd < bestD { bestD = dd; best = (di, pi, p) }
            }
        }
        return best
    }

    private func applyZoom(_ f: Float, _ ndc: SIMD2<Float>, _ aspect: Float) {
        guard f.isFinite, f > 0 else { return }
        if rider != nil {                       // riding: zooming out climbs back out of the head
            if f < 0.98 { stopRide() }
            return
        }
        let old = distTarget
        let new = min(max(old / f, Self.closest), 1)
        guard abs(new - old) > 1e-5 else { return }
        if new >= 0.999 { follow = nil; distTarget = 1; lookTarget = Self.homeLook; return }
        let L = currentTarget()
        if new < old {
            // Closer, keeping what is under the pointer where it is. A dragon there is followed.
            var w: SIMD3<Float>
            if follow == nil, let (di, pi, p) = pickDragon(ndc, aspect) {
                follow = (di, pi, L - p)
                w = p
            } else {
                let v = viewFrame(aspect)
                w = L + v.right * ndc.x * v.halfW + v.up * ndc.y * v.halfH
            }
            let nl = w + (L - w) * (new / old)
            if let fl = follow { follow = (fl.dragon, fl.part, nl - dragons[fl.dragon].part(fl.part)) } else { lookTarget = clampLook(nl) }
        } else {
            // Further: drift back towards the normal framing, arriving as the zoom does.
            if follow != nil, new > 0.55 { lookTarget = L; follow = nil }
            if follow == nil { lookTarget = clampLook(L + (Self.homeLook - L) * ((new - old) / (1 - old))) }
        }
        distTarget = new
    }

    private func applyPan(_ d: SIMD2<Float>, _ aspect: Float) {
        guard distTarget < 0.999, rider == nil else { return }
        let v = viewFrame(aspect)
        let delta = -(v.right * d.x * v.halfW + v.up * d.y * v.halfH)
        if let fl = follow {
            var o = fl.offset + delta
            if simd_length(o) > 2 { o = simd_normalize(o) * 2 }
            follow = (fl.dragon, fl.part, o)
        } else {
            lookTarget = clampLook(lookTarget + delta)
        }
    }

    private func clampLook(_ p: SIMD3<Float>) -> SIMD3<Float> {
        simd_clamp(p, SIMD3(-4, -3, -2.5), SIMD3(5, 3.2, 2.5))
    }

    private func moveCamera(_ dt: Float) {
        if let fl = follow, dragons[fl.dragon].isHidden { lookTarget = currentTarget(); follow = nil }
        let target = currentTarget()
        if follow != nil { lookTarget = target }
        lookAt += (target - lookAt) * min(dt * (follow == nil ? 7 : 9), 1)
        dist += (distTarget - dist) * min(dt * 8, 1)
        var pos = lookAt + baseOffset(time) * dist
        var aim = lookAt
        let up = SIMD3<Float>(0, 1, 0)
        var fov: Float = 36, near: Float = 0.1

        // Riding a dragon: you become it. The camera swoops to its eyes and the dragon fades away, and
        // from there the flower stays in the middle of the view as you circle it, rising and falling
        // with the dragon (pulled back a little if needed, so the whole bloom and the words round it fit).
        if let r = rider, r >= dragons.count || dragons[r].isHidden { stopRide() }
        let goal: Float = rider == nil ? 0 : 1
        rideT += min(max(goal - rideT, -dt * 1.2), dt * 1.1)
        if rideT > 0.0005, let ri = rider ?? lastRider, ri < dragons.count, let f = flower {
            let d = dragons[ri]
            let headP = d.headWorld
            let (bc, br) = bloomWorld(f)
            var out = SIMD3(headP.x - bc.x, 0, headP.z - bc.z)
            let reach = simd_length(out)
            out = reach > 1e-3 ? out / reach : SIMD3(0, 0, 1)
            let rise = min(max((headP.y - bc.y) * 0.5, -0.9), 0.7) + 0.08
            let need = br / (Self.rideBloomSize * tan(Self.rideFovMax * .pi / 360))
            let across = max(reach, sqrt(max(need * need - rise * rise, 0)))
            let seat: SIMD3<Float> = SIMD3(bc.x, bc.y + rise, bc.z) + out * across
            if !rideSeeded { ridePos = seat; rideVel = .zero; rideSeeded = true }
            let w: Float = 6
            let pull: SIMD3<Float> = (seat - ridePos) * (w * w) - rideVel * (2 * w)
            rideVel += pull * dt
            ridePos += rideVel * dt
            // Zoom so the bloom always looks the same size, with room round it for the lyrics.
            let dist = max(simd_distance(ridePos, bc), 0.3)
            let want = 2 * atan((br / dist) / Self.rideBloomSize) * 180 / .pi
            rideFov += (min(max(want, 40), Self.rideFovMax) - rideFov) * min(dt * 3, 1)
            let e = rideT * rideT * (3 - 2 * rideT)
            rideBloom = (bc, br, e)
            d.fade = 1 - smoothstep(0.25, 0.85, e)
            pos += (ridePos - pos) * e
            aim += (bc - aim) * e
            fov += (rideFov - fov) * e
            near += (0.03 - near) * e
        } else if rider == nil {
            lastRider = nil
            rideBloom = nil
        }
        for (i, d) in dragons.enumerated() where i != (rider ?? lastRider) && d.fade != 1 { d.fade = 1 }
        cameraNode.simdPosition = pos
        cameraNode.simdLook(at: aim, up: up, localFront: SIMD3(0, 0, -1))
        if let cam = cameraNode.camera {
            if abs(cam.fieldOfView - CGFloat(fov)) > 1e-3 { cam.fieldOfView = CGFloat(fov) }
            if abs(cam.zNear - Double(near)) > 1e-5 { cam.zNear = Double(near) }
        }
        // The backdrop always fills the view the same way, whatever the zoom, and knows where the
        // camera faces and where the flower is on screen.
        let widen = tan(fov * .pi / 360) / tan(18 * .pi / 180)
        backdrop.simdScale = SIMD3(widen, widen, 1)
        let front = cameraNode.simdConvertVector(SIMD3(0, 0, -1), to: nil)
        backdropHeading = atan2(front.x, -front.z)
        if let f = flower {
            let q = cameraNode.simdWorldTransform.inverse * SIMD4(f.simdConvertPosition(f.bloomFrame.centre, to: nil), 1)
            if q.z < -0.05 { backdropFocus = SIMD2(q.x, q.y) / (-q.z * tan(fov * .pi / 360)) }
        }
        // Where the bloom now sits on screen, for the lyrics that circle it: its middle, and how far
        // its petals reach from there on screen (each ring of the bloom, all the way round).
        var shown = RideFrame(amount: 0, centre: .zero, reach: SIMD3(0.45, 0.3, 0.3))
        if let (bc, br, e) = rideBloom, let f = flower {
            let view = cameraNode.simdWorldTransform.inverse
            let th = tan(fov * .pi / 360)
            let c = view * SIMD4(bc, 1)
            if c.z < -0.05 {
                let mid = SIMD2(c.x, c.y) / (-c.z * th)
                let toView = view * f.simdWorldTransform
                var reach = SIMD3<Float>(repeating: 0)
                for ring in f.bloomRings {
                    for k in 0..<16 {
                        let a = Float(k) * .pi / 8
                        let q = toView * SIMD4(ring.r * cos(a), ring.y, ring.r * sin(a), 1)
                        guard q.z < -0.05 else { reach = max(reach, SIMD3(repeating: br / (-c.z * th))); continue }
                        let o = SIMD2(q.x, q.y) / (-q.z * th) - mid
                        reach = max(reach, SIMD3(abs(o.x), o.y, -o.y))
                    }
                }
                shown = RideFrame(amount: e, centre: mid, reach: reach)
            }
        }
        lock.lock(); rideShown = shown; lock.unlock()
    }

    static func easeOutBack(_ x: Float) -> Float {
        let c1: Float = 1.4, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }

    static func easeOutCubic(_ x: Float) -> Float { 1 - pow(1 - min(max(x, 0), 1), 3) }
}

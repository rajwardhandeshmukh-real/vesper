import AppKit
import SceneKit
import Metal
import SwiftUI
import QuartzCore
import BloomCore

// Renders the flower + dragons to PNG frames with a made-up beat, for previewing without Music.
// Usage: BloomPreview <outDir> [seconds-per-song]
let args = CommandLine.arguments

extension BloomScene {
    /// One frame, its memory given back before the next: a song's worth of them in one go takes gigabytes.
    func frame(dt: Float, level: Float = 0) {
        autoreleasepool { tick(dt: dt, level: level); SCNTransaction.flush() }
    }
}

// Icon mode: BloomPreview --icon out.png  → the 1024² app icon: the note-bloom mark on a night tile.
if args.count > 2, args[1] == "--icon" {
    let png: Data = MainActor.assumeIsolated {
        let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
        let view = ZStack {
            tile.fill(RadialGradient(colors: [Color(red: 0.2, green: 0.05, blue: 0.15), Color(red: 0.035, green: 0.012, blue: 0.045)],
                                     center: UnitPoint(x: 0.4, y: 0.66), startRadius: 10, endRadius: 640))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.5), radius: 14, y: 10)
            LogoMark().frame(width: 660, height: 660).offset(x: -6, y: 4)
            tile.strokeBorder(Color(red: 1, green: 0.7, blue: 0.86).opacity(0.22), lineWidth: 3)
                .frame(width: 824, height: 824)
        }
        .frame(width: 1024, height: 1024)
        let r = ImageRenderer(content: view)
        r.scale = 1
        return NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
    }
    try! png.write(to: URL(fileURLWithPath: args[2]))
    exit(0)
}
// Live check: BloomPreview --fireswap seconds → a small on-screen view (as in the app) that keeps
// changing songs just after the ending fire, swapping the dragons at a different moment each time.
final class LiveTicker: NSObject, SCNSceneRendererDelegate {
    let scene: BloomScene
    var last: TimeInterval = 0
    init(scene: BloomScene) { self.scene = scene }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = last == 0 ? 1.0 / 60 : time - last
        last = time
        scene.tick(dt: Float(dt))
    }
}
// Still of the ending fire: BloomPreview --fire out.png
if args.count > 2, args[1] == "--fire" {
    let b = BloomScene()
    b.setViewHeight(1000)
    b.playsIntro = false
    b.show(genome: FlowerGenome.from(title: "Pink And White"), palette: Palette.fallback(seed: 2))
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    r.isPlaying = true
    let ticker = LiveTicker(scene: b)
    r.delegate = ticker
    var t = 0.0, shot: NSImage?
    for f in 0..<Int(5.4 * 60) {
        if f == 60 { b.playFinale() }
        t += 1 / 60
        let size = f == Int(5.4 * 60) - 1 ? CGSize(width: 1600, height: 1000) : CGSize(width: 160, height: 100)
        shot = r.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
    }
    if let tiff = shot?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: args[2]))
    }
    exit(0)
}

if args.count > 2, args[1] == "--fireswap" {
    let total = Double(args[2]) ?? 120
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let b = BloomScene()
    b.playsIntro = false
    let v = SCNView(frame: NSRect(x: 0, y: 0, width: 320, height: 200), options: nil)
    v.scene = b.scene
    v.pointOfView = b.cameraNode
    v.antialiasingMode = .multisampling4X
    v.preferredFramesPerSecond = 120
    v.rendersContinuously = true
    v.isPlaying = true
    let ticker = LiveTicker(scene: b)
    v.delegate = ticker
    let w = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 320, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.title = "Vesper fire check"
    w.contentView = v
    w.orderFrontRegardless()
    var cycle = 0
    func next() {
        cycle += 1
        b.show(genome: FlowerGenome.from(title: "Song number \(cycle)"), palette: Palette.fallback(seed: UInt64(cycle)))
        let swapAfter = 3.4 + 0.4 * Double((cycle - 1) % 15)
        print("cycle \(cycle): fire, then a new song \(swapAfter) s later"); fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            b.playFinale()
            DispatchQueue.main.asyncAfter(deadline: .now() + swapAfter) { next() }
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { next() }
    DispatchQueue.main.asyncAfter(deadline: .now() + total) { print("survived \(cycle) cycles"); exit(0) }
    app.run()
}

// Interface: BloomPreview --ui outDir [title] → the start screen, the playing view and the dragon's
// view, with the logo, the playback controls and the title drawn over real frames. The lyrics are
// made up (the website's own lines), never a real song's.
if args.count > 2, args[1] == "--ui" {
    let dir = URL(fileURLWithPath: args[2])
    let title = args.count > 3 ? args[3] : "Die For You"
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let size = CGSize(width: 1400, height: 860)
    let pal = [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C), RGB(hex: 0x1A0A2E)]
    let b = BloomScene()
    b.setViewHeight(size.height)
    b.playsIntro = false
    b.show(genome: FlowerGenome.from(title: title), palette: pal)
    b.setRhythm(.steady(bpm: 120, duration: 200))
    b.setSongClock(position: 30, playing: true, duration: 200)
    for _ in 0..<420 { b.frame(dt: 1 / 60) }
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    let normal = r.snapshot(atTime: 7, with: size, antialiasingMode: .multisampling4X)
    b.zoom(by: 2.4, at: SIMD2(0.35, 0.3), aspect: Float(size.width / size.height))
    for _ in 0..<120 { b.frame(dt: 1 / 60) }
    let close = r.snapshot(atTime: 9, with: size, antialiasingMode: .multisampling4X)
    b.resetView()
    b.ride(dragon: 0)
    for _ in 0..<240 { b.frame(dt: 1 / 60) }
    let riding = r.snapshot(atTime: 11, with: size, antialiasingMode: .multisampling4X)
    MainActor.assumeIsolated {
        let model = NowPlayingModel()
        model.onCommand = { _ in }
        model.setSong(id: "x", title: title, artist: "Sample Artist", album: "", palette: pal, duration: 200)
        model.setLyrics(LRC.parse("""
        [00:14.00]I will bloom before the chorus
        [00:18.00]Light me up in evening colours
        [00:46.00]turn me slowly, call my name
        """), synced: true)
        model.shuffle = true
        // A stand-in album cover from the palette.
        model.artwork = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: pal.map { NSColor(red: CGFloat($0.r), green: CGFloat($0.g), blue: CGFloat($0.b), alpha: 1) })!
                .draw(in: r, angle: -55)
            return true
        }
        @MainActor func save(_ v: some View, _ name: String) {
            let ir = ImageRenderer(content: v.frame(width: size.width, height: size.height))
            ir.scale = 1
            try! NSBitmapImageRep(cgImage: ir.cgImage!).representation(using: .png, properties: [:])!
                .write(to: dir.appendingPathComponent(name))
        }
        save(SplashView(palette: pal, scale: 1, shown: true), "ui_splash.png")
        @MainActor func playing(at t: Double) -> some View {
            model.setPosition(t, playing: true)
            return ZStack(alignment: .topLeading) {
                Image(nsImage: normal).resizable()
                LyricsView(model: model, scale: 1)
                    .frame(width: size.width * 0.4, height: size.height * 0.56, alignment: .leading)
                    .padding(.leading, 70)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.top, 60)
                NowPlayingBadge(model: model, scale: 1, maxText: size.width / 2 - 200 - 202)
                    .padding(.top, 34).padding(.leading, 70)
                TransportBar(model: model, scale: 1).padding(.top, 28).frame(maxWidth: .infinity, alignment: .top)
            }
        }
        save(playing(at: 19.2), "ui_playing.png")
        save(playing(at: 2.2), "ui_intro_dots.png")
        save(playing(at: 33), "ui_break_dots.png")
        save(playing(at: 43.8), "ui_break_dots_late.png")
        save(ZStack(alignment: .topLeading) {
            Image(nsImage: riding).resizable()
            RideTitle(model: model, scale: 1).frame(maxWidth: .infinity, alignment: .top)
            TransportBar(model: model, scale: 0.92).padding(.trailing, 34).padding(.bottom, 30)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            RecenterButton(palette: pal, scale: 1) {}.padding(.trailing, 34).padding(.bottom, 94)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }, "ui_riding.png")
        save(ZStack(alignment: .topLeading) {
            Image(nsImage: close).resizable()
            NowPlayingBadge(model: model, scale: 1, maxText: size.width / 2 - 200 - 202)
                .padding(.top, 34).padding(.leading, 70)
            TransportBar(model: model, scale: 1).padding(.top, 28).frame(maxWidth: .infinity, alignment: .top)
            RecenterButton(palette: pal, scale: 1) {}.padding(.trailing, 34).padding(.bottom, 30)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }, "ui_zoomed.png")
        // The whole ride as in full screen on a Mac with a notch (black here), the words round the flower
        // at three moments and the loudest they get.
        let full = CGSize(width: 1470, height: 956), sc = full.height / 860 < full.width / 1400 ? full.height / 860 : full.width / 1400
        model.topInset = 38
        let sung = [("Light", 1.0), ("me", 1.32), ("up", 1.32), ("in", 1.0), ("evening", 1.32), ("colours", 1.32)].enumerated().map {
            LyricWord(text: $1.0, time: 10 + Double($0) * 0.5, end: 10.5 + Double($0) * 0.5, loud: $1.1)
        }
        for k in 0..<3 {
            for _ in 0..<150 { b.frame(dt: 1 / 60) }
            let shot = r.snapshot(atTime: 14 + Double(k) * 2.5, with: full, antialiasingMode: .multisampling4X), ride = b.rideFrame
            let ir = ImageRenderer(content: ZStack(alignment: .topLeading) {
                Image(nsImage: shot).resizable()
                Canvas { g, s in
                    LyricRing.draw(&g, size: s, lines: [LyricLine(time: 10, text: "Light me up in evening colours", end: 13.2, words: sung)],
                                   time: 12.3, frame: ride, scale: sc, topInset: 38, palette: pal)
                }
                RideTitle(model: model, scale: sc).frame(maxWidth: .infinity, alignment: .top)
                Color.black.frame(width: 190, height: 38).frame(maxWidth: .infinity, alignment: .top)
            }.frame(width: full.width, height: full.height))
            ir.scale = 1
            try! NSBitmapImageRep(cgImage: ir.cgImage!).representation(using: .png, properties: [:])!
                .write(to: dir.appendingPathComponent("ui_ride_notch_\(k).png"))
        }
        model.topInset = 0
        save(ZStack {
            Color(red: 0.03, green: 0.01, blue: 0.04)
            LogoMark().frame(width: 700, height: 700)
        }, "ui_logo.png")
    }
    exit(0)
}
// Lyrics: BloomPreview --lyrics outDir [title] → the lyrics over a grown frame at chosen moments: a line
// rising in, a held note, a second voice coming in under it, a line falling away as the next rises, a
// shout, the chorus and a long line. The words are made up, never a real song's.
if args.count > 2, args[1] == "--lyrics" {
    let dir = URL(fileURLWithPath: args[2])
    let title = args.count > 3 ? args[3] : "Die For You"
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let size = CGSize(width: 1400, height: 860)
    let palettes: [(String, [RGB])] = [
        ("rose", [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C), RGB(hex: 0x1A0A2E)]),
        ("sea", [RGB(hex: 0x00838F), RGB(hex: 0xFFB300), RGB(hex: 0x0D1B2A), RGB(hex: 0x1B263B)]),
    ]
    // Word by word, as a lyrics service with real word timing gives them.
    func line(_ start: Double, _ words: [(String, Double)]) -> LyricLine {
        var t = start, out: [LyricWord] = []
        for (w, d) in words { out.append(LyricWord(text: w, time: t, end: t + d)); t += d }
        return LyricLine(time: start, text: words.map(\.0).joined(separator: " "), end: t, words: out)
    }
    let lines: [LyricLine] = [
        line(10, [("Light", 0.3), ("me", 0.2), ("up", 0.4), ("in", 0.2), ("evening", 0.5), ("colours", 2.2)]),
        line(14.2, [("(evening", 0.5), ("colours)", 0.9)]),
        line(17, [("I", 0.2), ("said", 0.3), ("NO,", 0.6), ("not", 0.3), ("tonight!", 1.2)]),
        line(21, [("Turn", 0.3), ("me", 0.2), ("slowly,", 0.6), ("call", 0.3), ("my", 0.2), ("name", 1.4)]),
        line(25.5, [("Every", 0.3), ("petal", 0.35), ("falls", 0.35), ("like", 0.2), ("rain", 0.5), ("upon", 0.3),
                    ("the", 0.15), ("river", 0.4), ("where", 0.25), ("we", 0.15), ("used", 0.25), ("to", 0.15),
                    ("wander", 0.5), ("(wander)", 0.8)]),
        line(40, [("Turn", 0.3), ("me", 0.2), ("slowly,", 0.6), ("call", 0.3), ("my", 0.2), ("name", 1.4)]),
        line(50, [("Ooh", 0.5), ("sooo", 1.6), ("high", 0.5)]),
    ]
    let moments: [(String, Double)] = [
        ("1_rising_in", 9.78), ("2_held_note", 12.6), ("3_second_voice_in", 14.35), ("4_all_sung", 15.6),
        ("5_going_a", 16.3), ("5_going_b", 16.42), ("5_going_c", 16.55), ("5_going_d", 16.75), ("5_going_e", 17.0),
        ("6_shout", 18.9), ("7_chorus", 23.6), ("7_going", 25.2), ("8_long_line", 30.2),
        ("9_stretched", 51.2),
    ]
    for (name, pal) in palettes {
        let b = BloomScene()
        b.setViewHeight(size.height)
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: title), palette: pal)
        b.setRhythm(.steady(bpm: 120, duration: 200))
        b.setSongClock(position: 30, playing: true, duration: 200)
        for _ in 0..<420 { b.frame(dt: 1 / 60) }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = b.scene
        r.pointOfView = b.cameraNode
        let frame = r.snapshot(atTime: 7, with: size, antialiasingMode: .multisampling4X)
        MainActor.assumeIsolated {
            let model = NowPlayingModel()
            model.setSong(id: "x", title: title, artist: "Sample Artist", album: "", palette: pal, duration: 200)
            model.setLyrics(lines, synced: true)
            model.setRhythm(.steady(bpm: 120, duration: 200))
            for (shot, t) in moments where name == "rose" || shot.hasPrefix("2") || shot.hasPrefix("4") {
                model.setPosition(t - LyricStage.ahead, playing: false)
                let v = ZStack(alignment: .topLeading) {
                    Image(nsImage: frame).resizable()
                    LyricsView(model: model, scale: 1)
                        .frame(width: size.width * 0.4, height: size.height * 0.56, alignment: .leading)
                        .padding(.leading, 70)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .padding(.top, 60)
                }
                .frame(width: size.width, height: size.height)
                let ir = ImageRenderer(content: v)
                ir.scale = 1
                try! NSBitmapImageRep(cgImage: ir.cgImage!).representation(using: .png, properties: [:])!
                    .write(to: dir.appendingPathComponent("lyrics_\(name)_\(shot).png"))
            }
        }
    }
    exit(0)
}

// Dragon close-ups: BloomPreview --dragon outDir [title] → the first dragon from several angles.
if args.count > 2, args[1] == "--dragon" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let b = BloomScene()
    b.setViewHeight(640)
    b.playsIntro = false
    b.focus = SIMD3(0, 0.3, 0)
    b.show(genome: FlowerGenome.from(title: args.count > 3 ? args[3] : "Die For You"), palette: [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)])
    let freeze = ProcessInfo.processInfo.environment["DRAGON_T"].flatMap(Double.init) ?? 6
    for _ in 0..<Int(60 * freeze) { b.frame(dt: 1 / 60) }
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    let d = b.dragons[0]
    let h = d.headWorld, f = d.headForward
    let side = simd_normalize(simd_cross(f, SIMD3(0, 1, 0)))
    let mid = d.bodyWorld(14)
    // (camera position, look at, field of view)
    let shots: [(SIMD3<Float>, SIMD3<Float>, CGFloat)] = [
        (h + side * 0.9 + SIMD3(0, 0.12, 0) + f * 0.1, h, 30),                    // head, side
        (h + f * 0.85 + side * 0.45 + SIMD3(0, 0.25, 0), h, 32),                  // head, 3/4 front
        (h + SIMD3(0, 0.9, 0) - f * 0.2 + side * 0.2, h, 32),                      // head, from above
        (mid + side * 2.4 + SIMD3(0, 0.6, 0), mid, 40),                            // whole front half
    ]
    for (i, s) in shots.enumerated() {
        b.cameraNode.simdPosition = s.0
        b.cameraNode.simdLook(at: s.1)
        b.cameraNode.camera?.fieldOfView = s.2
        let img = r.snapshot(atTime: freeze, with: CGSize(width: 960, height: 640), antialiasingMode: .multisampling4X)
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(String(format: "d_%02d.png", i)))
    }
    exit(0)
}
// Timing: BloomPreview --bench → how long one frame's update takes (median, 95th percentile, worst).
if args.count > 1, args[1] == "--bench" {
    let b = BloomScene()
    b.playsIntro = false
    b.show(genome: FlowerGenome.from(title: "Die For You"), palette: [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)])
    for _ in 0..<200 { b.frame(dt: 1 / 60) }
    var times: [Double] = []
    for i in 0..<1200 {
        if i % 30 == 0 { b.beat(strength: 0.8) }
        if i % 400 == 0 { b.drop() }
        let t0 = CACurrentMediaTime(); b.frame(dt: 1 / 60); times.append((CACurrentMediaTime() - t0) * 1000)
    }
    times.sort()
    print(String(format: "tick ms: median %.2f  p95 %.2f  worst %.2f", times[600], times[1140], times.last!))
    // Drawing: the slowest kinds of flower at a full Retina window (reading the picture back is included).
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    for kind in [FlowerKind.rose, .lily, .cosmos] {
        var g = FlowerGenome.from(title: "Die For You")
        g.forcedKind = kind
        b.show(genome: g, palette: [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)])
        for _ in 0..<200 { b.frame(dt: 1 / 60) }
        var draws: [Double] = []
        for i in 0..<40 {
            autoreleasepool {
                b.frame(dt: 1 / 60)
                let t0 = CACurrentMediaTime()
                _ = r.snapshot(atTime: 10 + Double(i) / 60, with: CGSize(width: 2940, height: 1800), antialiasingMode: .multisampling4X)
                draws.append((CACurrentMediaTime() - t0) * 1000)
            }
        }
        draws.sort()
        print(String(format: "draw ms, %@: median %.1f  worst %.1f", kind.rawValue, draws[20], draws.last!))
    }
    // The bud: how long one step of its opening takes, for the kind with the most petals in it.
    var g = FlowerGenome.from(title: "Die For You")
    g.forcedKind = .dahlia
    b.show(genome: g, palette: [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)])
    b.frame(dt: 1 / 60)
    var steps: [Double] = []
    for i in 0..<200 {
        let t0 = CACurrentMediaTime()
        _ = b.previewBud(Float(i) / 200)
        steps.append((CACurrentMediaTime() - t0) * 1000)
    }
    steps.sort()
    print(String(format: "bud step ms: median %.2f  worst %.2f", steps[100], steps.last!))
    exit(0)
}
// Riding: BloomPreview --ride outDir [title] → what dragon 0 sees, from the swoop in onwards.
if args.count > 2, args[1] == "--ride" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let title = args.count > 3 ? args[3] : "Die For You"
    let b = BloomScene()
    b.setViewHeight(700)
    b.playsIntro = false
    b.focus = SIMD3(0, 0.3, 0)
    let pal = [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)]
    b.show(genome: FlowerGenome.from(title: title), palette: pal)
    for _ in 0..<360 { b.frame(dt: 1 / 60) }
    b.ride(dragon: 0)
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    // Made-up lines (word by word, evenly timed) to see the ring of lyrics, two with a second voice.
    let sample = ["Under the glass the night is burning slow (burning slow)",
                  "Every word I never said is circling you",
                  "Hold on (hold on, hold on)",
                  "Green fire on the wind and nowhere left to go but round and round the flower"]
    var lines: [LyricLine] = []
    for (i, text) in sample.enumerated() {
        let start = 0.6 + Double(i) * 2.6
        let words = text.split(separator: " ").map(String.init)
        let step = 1.9 / Double(words.count)
        lines.append(LyricLine(time: start, text: text, end: start + 2.1,
                               words: words.enumerated().map { LyricWord(text: $1, time: start + Double($0) * step, end: start + Double($0 + 1) * step) }))
    }
    lines = Voices.prepare(lines)
    let size = CGSize(width: 1120, height: 700)
    var shot = 0, t = 6.0
    for f in 1...720 {                                   // 12 s; a beat every half second
        if f % 30 == 0 { b.beat(strength: 0.8) }
        b.frame(dt: 1 / 60); t += 1 / 60
        if [24, 50, 80, 115, 168, 200, 280, 390, 456, 520, 600, 700].contains(f) {   // 168, 456: second voices
            let frameImg = r.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
            let ride = b.rideFrame
            let songT = Double(f) / 60 - 0.4
            let png: Data = MainActor.assumeIsolated {
                let view = ZStack(alignment: .top) {
                    Image(nsImage: frameImg).resizable().frame(width: size.width, height: size.height)
                    Canvas { g, sz in LyricRing.draw(&g, size: sz, lines: lines, time: songT, frame: ride, scale: 0.81, palette: pal) }
                        .frame(width: size.width, height: size.height)
                    VStack(spacing: 5) {
                        Text(title).font(.system(size: 24, weight: .regular, design: .serif).italic()).foregroundStyle(.white.opacity(0.96))
                        Text("SAMPLE ARTIST").font(.system(size: 8.5, weight: .semibold, design: .serif)).tracking(2.1).foregroundStyle(.pink.opacity(0.6))
                    }
                    .padding(.top, 24).opacity(Double(min(max((ride.amount - 0.5) / 0.5, 0), 1)))
                }
                .frame(width: size.width, height: size.height)
                let ir = ImageRenderer(content: view)
                ir.scale = 1
                let cg = ir.cgImage!
                return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
            }
            try! png.write(to: dir.appendingPathComponent(String(format: "r_%02d.png", shot)))
            shot += 1
        }
    }
    exit(0)
}
// Album colours: BloomPreview --art artwork.png out.png [title] → one frame with that cover's colours.
if args.count > 3, args[1] == "--art" {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let pal = Palette.extract(from: img)
    print(pal.map { String(format: "(%.2f %.2f %.2f)", $0.r, $0.g, $0.b) }.joined(separator: " "))
    let b = BloomScene()
    b.setViewHeight(700)
    b.playsIntro = false
    b.focus = SIMD3(0, 0.3, 0)
    b.show(genome: FlowerGenome.from(title: args.count > 4 ? args[4] : "Bound 2"), palette: pal)
    for _ in 0..<480 { b.frame(dt: 1 / 60) }
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    let shot = r.snapshot(atTime: 8, with: CGSize(width: 1120, height: 700), antialiasingMode: .multisampling4X)
    try! NSBitmapImageRep(data: shot.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
    exit(0)
}
// Website scene: BloomPreview --webexport outDir "Title" → the grown flower and its dragons, as the app
// shows them after 8 s, written for the website's live 3D copy (see WebExport).
if args.count > 3, args[1] == "--webexport" {
    let dir = URL(fileURLWithPath: args[2])
    let b = BloomScene()
    b.playsIntro = false
    b.show(genome: FlowerGenome.from(title: args[3]), palette: [0xC2185B, 0xF8BBD0, 0x4A148C].map { RGB(hex: $0) })
    let length = 3600.0
    b.setRhythm(Rhythm.steady(bpm: 84, duration: length, punch: 0.6))
    b.setSongClock(position: 0, playing: true, duration: length)
    for _ in 0..<(60 * 8) { b.frame(dt: 1 / 60, level: 0.3) }
    do {
        print(try WebExport.write(b, to: dir))
    } catch {
        print("✗ \(error.localizedDescription)"); exit(1)
    }
    exit(0)
}

// Website loop: BloomPreview --loop outDir "Title" seconds width height → 30 fps frames of a grown
// flower, framed as in the app (to the right), turning with the dragons circling and the glow keeping
// a gentle beat. The song is made long, so no petal falls and no fire comes within the frames.
if args.count > 6, args[1] == "--loop" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let secs = Double(args[4])!, size = CGSize(width: Double(args[5])!, height: Double(args[6])!)
    let b = BloomScene()
    b.setViewHeight(size.height)
    b.playsIntro = false
    b.show(genome: FlowerGenome.from(title: args[3]), palette: [0xC2185B, 0xF8BBD0, 0x4A148C].map { RGB(hex: $0) })
    let length = 3600.0                      // the first petal would leave at 30 s
    b.setRhythm(Rhythm.steady(bpm: 84, duration: length, punch: 0.6))
    b.setSongClock(position: 0, playing: true, duration: length)
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    r.scene = b.scene
    r.pointOfView = b.cameraNode
    var t = 0.0
    for _ in 0..<(60 * 8) { b.frame(dt: 1 / 60, level: 0.3); t += 1 / 60 }   // grown, dragons settled
    for i in 0..<Int((secs * 30).rounded()) {
        b.frame(dt: 1 / 30, level: 0.3)
        t += 1 / 30
        let img = r.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
        try! NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            .write(to: dir.appendingPathComponent(String(format: "f_%04d.png", i)))
    }
    print("rendered \(Int((secs * 30).rounded())) frames, ending \(String(format: "%.1f", t)) s into the song")
    exit(0)
}
// Other languages: BloomPreview --languages outDir → one sheet of a line half sung in each of many
// scripts, as the lyrics view draws it, and one as the dragon's ring does. The words are made up.
if args.count > 2, args[1] == "--languages" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let all: [(String, String)] = [
        ("Hindi", "रात में फूल धीरे धीरे खिलता है (खिलता है)"), ("Punjabi", "ਰਾਤ ਨੂੰ ਫੁੱਲ ਹੌਲੀ ਹੌਲੀ ਖਿੜਦਾ ਹੈ"),
        ("Bengali", "রাতে ফুল ধীরে ধীরে ফোটে"), ("Tamil", "இரவில் பூ மெதுவாக மலர்கிறது"),
        ("Telugu", "రాత్రి పువ్వు నెమ్మదిగా వికసిస్తుంది"), ("Malayalam", "രാത്രിയിൽ പൂവ് പതുക്കെ വിരിയുന്നു"),
        ("Japanese", "夜の庭で花がゆっくり目を覚ます（目を覚ます）"), ("Chinese", "夜里的花园慢慢开出一朵花"),
        ("Korean", "밤의 정원에서 꽃이 천천히 피어나요"), ("Thai", "ดอกไม้ค่อยๆบานในคืนที่เงียบสงบ"),
        ("Arabic", "في الليل تتفتح الزهرة ببطء (ببطء)"), ("Urdu", "رات کو پھول آہستہ کھلتا ہے"),
        ("Hebrew", "בלילה הפרח נפתח לאט"), ("Russian", "Ночью цветок медленно раскрывается"),
        ("Greek", "Τη νύχτα το λουλούδι ανοίγει αργά"), ("Vietnamese", "Đêm xuống đóa hoa khẽ nở trong vườn"),
        ("Turkish", "Gece çiçek yavaşça açılır"), ("Kannada", "ರಾತ್ರಿ ಹೂವು ನಿಧಾನವಾಗಿ ಅರಳುತ್ತದೆ"), ("Burmese", "ညမှာ ပန်းလေးပွင့်တယ်"),
        ("English", "At night the flower slowly opens"),
    ]
    let samples = args.count > 3 ? all.filter { args[3...].contains($0.0) } : all       // only the languages named, if any
    let pal = [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C), RGB(hex: 0x1A0A2E)]
    let across = 3
    MainActor.assumeIsolated {
        @MainActor func model(_ text: String) -> NowPlayingModel {
            let m = NowPlayingModel()
            m.setSong(id: "x", title: "Sample", artist: "", album: "", palette: pal, duration: 60)
            m.setLyrics(LRC.parse("[00:10.00]\(text)\n[00:14.00]\(text)\n[00:18.00]\(text)"), synced: true)
            return m
        }
        @MainActor func sheet(_ name: String, cell: CGSize, _ draw: @escaping @MainActor (NowPlayingModel) -> AnyView) {
            // One language at a time: all of them in one picture would take over a gigabyte.
            let rows = (samples.count + across - 1) / across, gap = 2
            let w = Int(cell.width) + gap, h = Int(cell.height) + gap
            let g = CGContext(data: nil, width: across * w, height: rows * h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (k, (language, text)) in samples.enumerated() {
                autoreleasepool {
                    let ir = ImageRenderer(content: ZStack(alignment: .topLeading) {
                        Color(red: 0.12, green: 0.03, blue: 0.1)
                        draw(model(text))
                        Text(language).font(.system(size: 13)).foregroundStyle(.white.opacity(0.5)).padding(8)
                    }.frame(width: cell.width, height: cell.height).clipped())
                    ir.scale = 1
                    g.draw(ir.cgImage!, in: CGRect(origin: CGPoint(x: k % across * w, y: (rows - 1 - k / across) * h + gap), size: cell))
                }
                CATransaction.flush()
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))      // lets what it drew with go
            }
            try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
                .write(to: dir.appendingPathComponent(name))
        }
        sheet("languages_line.png", cell: CGSize(width: 560, height: 270)) { m in
            m.setPosition(15.3 - LyricStage.ahead, playing: false)
            return AnyView(LyricsView(model: m, scale: 1).padding(.leading, 30).padding(.trailing, 20))
        }
        sheet("languages_ring.png", cell: CGSize(width: 560, height: 420)) { m in
            AnyView(Canvas { g, size in
                LyricRing.draw(&g, size: size, lines: m.shownLyrics, time: 15.3,
                               frame: .init(amount: 1, centre: SIMD2(0, -0.1), reach: SIMD3(1.0, 0.6, 0.5)),
                               scale: 0.9, palette: pal)
            })
        }
    }
    exit(0)
}
// Stems: BloomPreview --stem outDir ["Title"] [kind …]  → each kind of flower whole, then its neck and its
// leaves close up, without the dragons.
if args.count > 2, args[1] == "--stem" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let title = args.count > 3 ? args[3] : "Die For You"
    let kinds = args.count > 4 ? args[4...].compactMap(FlowerKind.init) : FlowerKind.allCases
    let palettes: [[UInt32]] = [[0xC2185B, 0xF8BBD0, 0x4A148C], [0x2B59C3, 0x9DB4C0, 0x7B2CBF], [0xE63946, 0xF1FAEE, 0x1D3557]]
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    for (i, kind) in kinds.enumerated() {
        autoreleasepool {
            let b = BloomScene()
            b.setViewHeight(900)
            b.playsIntro = false
            b.focus = SIMD3(0, 0.3, 0)
            var g = FlowerGenome.from(title: title)
            g.forcedKind = kind
            b.show(genome: g, palette: palettes[i % palettes.count].map { RGB(hex: $0) })
            for _ in 0..<(60 * 5) { b.frame(dt: 1 / 60) }
            b.dragons.forEach { $0.isHidden = true }
            r.scene = b.scene
            r.pointOfView = b.cameraNode
            // (name, camera position, look at, field of view)
            let shots: [(String, SIMD3<Float>, SIMD3<Float>, CGFloat)] = [
                ("whole", SIMD3(0, 0.55, 7.4), SIMD3(0, 0.15, 0), 36),
                ("neck", SIMD3(1.6, -0.75, 2.6), SIMD3(0, -0.15, -0.1), 34),
                ("leaves", SIMD3(0, -0.6, 4.2), SIMD3(0, -1.2, 0), 30),
                ("words", SIMD3(0.1, -0.6, 3.2), SIMD3(-0.2, -1.1, 0), 15),
            ] + (1...3).map { q in                                  // the flower turns: how it looks a quarter on
                let a = Float(q) * .pi / 2
                return ("side\(q)", SIMD3(sin(a) * 7.4, 0.55, cos(a) * 7.4), SIMD3(0, 0.15, 0), 36)
            }
            for s in shots {
                b.cameraNode.simdPosition = s.1
                b.cameraNode.simdLook(at: s.2)
                b.cameraNode.camera?.fieldOfView = s.3
                let img = r.snapshot(atTime: 5, with: CGSize(width: 1200, height: 900), antialiasingMode: .multisampling4X)
                let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
                try! rep.representation(using: .png, properties: [:])!
                    .write(to: dir.appendingPathComponent("\(kind.rawValue)_\(s.0).png"))
            }
        }
    }
    exit(0)
}
// The bud beside the flower, opening: BloomPreview --bud outDir ["Title"] [kind…]
// → <kind>_bud_0…4.png (close up) and <kind>_song_0…4.png (the whole flower), a quarter of the song apart;
// <kind>_end_0…1.png: the window in the song's last seconds, before the fire and with it.
if args.count > 2, args[1] == "--bud" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let title = args.count > 3 ? args[3] : "Die For You"
    let kinds = args.count > 4 ? args[4...].compactMap(FlowerKind.init) : FlowerKind.allCases
    let palettes: [[UInt32]] = [[0xC2185B, 0xF8BBD0, 0x4A148C], [0x2B59C3, 0x9DB4C0, 0x7B2CBF], [0xE63946, 0xF1FAEE, 0x1D3557]]
    let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
    for (i, kind) in kinds.enumerated() {
        autoreleasepool {
            let b = BloomScene()
            b.setViewHeight(800)
            b.playsIntro = false
            b.focus = SIMD3(0, 0.3, 0)
            var g = FlowerGenome.from(title: title)
            g.forcedKind = kind
            b.show(genome: g, palette: palettes[i % palettes.count].map { RGB(hex: $0) })
            for _ in 0..<(30 * 5) { b.frame(dt: 1 / 30) }
            r.scene = b.scene
            r.pointOfView = b.cameraNode
            func save(_ name: String, _ size: CGSize, _ t: Double) {
                let img = r.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
                try! NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!
                    .write(to: dir.appendingPathComponent("\(kind.rawValue)_\(name).png"))
            }
            let usual = b.cameraNode.camera?.fieldOfView
            for q in 0...4 {
                let (at, out) = b.previewBud(Float(q) / 4)
                for (name, eye, look, view) in [("bud", at + out * 2.3 + SIMD3(0, 0.55, 0), at + SIMD3(0, 0.1, 0), CGFloat(24)),
                                                ("song", simd_normalize(out) * 7.4 + SIMD3(0, 0.55, 0), SIMD3(0, 0.15, 0), 36)] {
                    b.cameraNode.simdPosition = eye
                    b.cameraNode.simdLook(at: look)
                    b.cameraNode.camera?.fieldOfView = view
                    save("\(name)_\(q)", CGSize(width: 800, height: 800), 5)
                }
            }
            b.dragons.forEach { $0.isHidden = false }
            b.cameraNode.camera?.fieldOfView = usual ?? 36
            b.focus = SIMD3(1.2, 0.3, 0)
            b.setSongClock(position: 193, playing: true, duration: 200)        // the fire starts 6.5 s before the end
            for i in 0..<84 {
                b.frame(dt: 1 / 30)
                let t = 5 + Double(i) / 30
                if i == 10 { save("end_0", CGSize(width: 1200, height: 750), t) } else if i == 83 { save("end_1", CGSize(width: 1200, height: 750), t) }
                else { _ = r.snapshot(atTime: t, with: CGSize(width: 64, height: 40), antialiasingMode: .none) }
            }
        }
    }
    exit(0)
}
// Stills mode: BloomPreview --stills outDir "Title A" "Title B" …  → one grown frame per title.
if args.count > 3, args[1] == "--stills" {
    let dir = URL(fileURLWithPath: args[2])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let palettes: [[UInt32]] = [[0xC2185B, 0xF8BBD0, 0x4A148C], [0xF4B942, 0xD9822B, 0x2E5266],
                                [0x2B59C3, 0x9DB4C0, 0x7B2CBF], [0xE63946, 0xF1FAEE, 0x1D3557],
                                [0x9B5DE5, 0xF15BB5, 0x00BBF9]]
    for (i, title) in args[3...].enumerated() {
        let wide = ProcessInfo.processInfo.environment["STILL_W"].flatMap(Double.init) ?? 1280
        let b = BloomScene()
        b.setViewHeight(wide * 0.625)
        b.playsIntro = false
        b.focus = SIMD3(0, 0.3, 0)
        let g = FlowerGenome.from(title: title)
        b.show(genome: g, palette: palettes[i % palettes.count].map { RGB(hex: $0) })
        for _ in 0..<(60 * 7) { b.frame(dt: 1 / 60) }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = b.scene
        r.pointOfView = b.cameraNode
        let img = r.snapshot(atTime: 7, with: CGSize(width: wide, height: wide * 0.625), antialiasingMode: .multisampling4X)
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(String(format: "s_%02d.png", i)))
        print(i, title, g.kind.rawValue)
    }
    exit(0)
}

let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "preview")
let secs = args.count > 2 ? Double(args[2])! : 7
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let songs: [(String, [UInt32])] = [
    ("Blinding Lights", [0xC81D25, 0x1B1B3A, 0xF2A65A, 0x3A0CA3, 0x101010]),
    ("Here Comes The Sun", [0xF4B942, 0x4A90A4, 0xE8D5A3, 0x2E5266, 0xD9822B]),
    ("Ocean Eyes", [0x2B59C3, 0x9DB4C0, 0x253C78, 0xD3E5F0, 0x111D4A]),
]

let bloom = BloomScene()
bloom.setViewHeight(800)
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
renderer.scene = bloom.scene
renderer.pointOfView = bloom.cameraNode
let fps = 30.0
let size = CGSize(width: 1280, height: 800)
var frame = 0
var t = 0.0
let bpms: [Double] = [120, 104, 132]
let songSecs: [Double] = [secs * 3, secs, secs]  // the first is long enough to watch every petal fall
var lastKind: FlowerKind? = nil
for (n, (title, hexes)) in songs.enumerated() {
    let pal = hexes.map { RGB(hex: $0) }
    let genome = FlowerGenome.from(title: title).avoiding(lastKind)   // as the app does: never the same kind twice in a row
    lastKind = genome.kind
    print(title, genome.kind.rawValue)
    bloom.show(genome: genome, palette: pal)
    // The beats come from the rhythm, played against the song's clock, as in the app.
    var rhythm = Rhythm.steady(bpm: bpms[n], duration: songSecs[n], punch: 0.9)
    rhythm.drops = [songSecs[n] * 0.4]
    bloom.setRhythm(rhythm)
    bloom.setSongClock(position: 0, playing: true, duration: songSecs[n])
    let start = t
    while t - start < songSecs[n] {
        bloom.tick(dt: Float(1 / fps), level: 0.3)
        let img = renderer.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
        let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
        try! rep.representation(using: .png, properties: [:])!
            .write(to: out.appendingPathComponent(String(format: "f_%04d.png", frame)))
        frame += 1
        t += 1 / fps
    }
    print("rendered \(title)")
}

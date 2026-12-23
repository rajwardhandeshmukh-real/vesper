import Testing
import Foundation
import SceneKit
import AppKit
@testable import BloomCore

/// The flower glows in every album's colours, and its words can still be made out when the beat is at its
/// brightest.
@Suite struct FlowerGlowTests {
    /// As many pixels high as the bloom's part of a full Retina screen: in fewer, thin words lose their light.
    static let H = 1800, W = 1620
    struct Light { var all: Float, round: Float, white: Float }
    private func pixels(_ r: SCNRenderer, _ time: Float) -> [UInt8] {
        let img = r.snapshot(atTime: Double(time), with: CGSize(width: Self.W, height: Self.H), antialiasingMode: .multisampling4X)
        let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        var px = [UInt8](repeating: 0, count: Self.W * Self.H * 4)
        let ctx = CGContext(data: &px, width: Self.W, height: Self.H, bitsPerComponent: 8, bytesPerRow: Self.W * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: Self.W, height: Self.H))
        return px
    }

    /// The bloom's own light on screen, at rest and on a full beat: how much brighter it is than the
    /// backdrop behind it (0 … 255), the same for the glow round its words alone, where no word is drawn,
    /// and how much of it is plain white.
    private func look(_ kind: FlowerKind, _ palette: [RGB]) -> (rest: Light, beat: Light) {
        let b = BloomScene()
        b.playsIntro = false
        b.focus = SIMD3(0, 0.3, 0)
        b.setViewHeight(CGFloat(Self.H))
        var g = FlowerGenome.from(title: "Smooth Operator")
        g.forcedKind = kind
        b.show(genome: g, palette: palette)
        for _ in 0..<90 { b.frame(dt: 1 / 60) }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = b.scene; r.pointOfView = b.cameraNode
        let f = b.flower!, cam = b.cameraNode.camera!
        func measure() -> Light {
            for d in b.dragons { d.isHidden = true }
            f.isHidden = true; let back = pixels(r, b.time)
            f.isHidden = false; let px = pixels(r, b.time)
            let shine = cam.bloomIntensity
            cam.bloomIntensity = 0; let bare = pixels(r, b.time)
            cam.bloomIntensity = shine
            // A circle round the bloom, from where it is in the scene.
            let c = b.cameraNode.simdWorldTransform.inverse * SIMD4(f.simdConvertPosition(f.bloomFrame.centre, to: nil), 1)
            let unit = Float(Self.H) / 2 / (-c.z * tan(Float(18) * .pi / 180))
            let x0 = Float(Self.W) / 2 + c.x * unit, y0 = Float(Self.H) / 2 - c.y * unit, reach = 1.25 * f.bloomFrame.radius * unit
            var light: Float = 0, white: Float = 0, n: Float = 0, round: Float = 0, m: Float = 0
            for y in 0..<Self.H { for x in 0..<Self.W where hypot(Float(x) - x0, Float(y) - y0) < reach {
                let i = (y * Self.W + x) * 4
                func over(_ p: [UInt8]) -> Float {
                    Float(max(Int(p[i]) - Int(back[i]), Int(p[i + 1]) - Int(back[i + 1]), Int(p[i + 2]) - Int(back[i + 2]), 0))
                }
                let l = over(px)
                light += l; n += 1
                if over(bare) < 2 { round += l; m += 1 }
                if min(px[i], px[i + 1], px[i + 2]) > 238 { white += 1 }
            } }
            return Light(all: light / n, round: round / max(m, 1), white: white / n)
        }
        let rest = measure()
        b.beat(strength: 1); for _ in 0..<6 { b.frame(dt: 1 / 60) }
        return (rest, measure())
    }

    static let albums: [(name: String, colours: [RGB])] = [
        ("pink", [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)]),
        ("green", [RGB(hex: 0x1DB88F), RGB(hex: 0x0E6B5C), RGB(hex: 0xBFF5E0)]),
        ("blue", [RGB(hex: 0x1D3FB8), RGB(hex: 0x0A1A50), RGB(hex: 0x7A4FD0)]),
        ("amber", [RGB(hex: 0xC9822B), RGB(hex: 0x12384A), RGB(hex: 0xE8E2D4)])]
    /// The light each flower gave in version 1.3.0, measured the same way, in each album: all of it and the glow
    /// round its words, at rest and on a full beat. On a full screen that glow was a thin line.
    static let before: [FlowerKind: [(rest: Float, restRound: Float, beat: Float, beatRound: Float)]] = [
        .rose: [(53, 15.8, 66, 25.7), (54, 17.4, 66, 26.9), (59, 18.3, 75, 29.8), (57, 18.0, 71, 28.5)],
        .peony: [(79, 24.8, 99, 40.3), (83, 29.5, 100, 44.5), (86, 29.0, 111, 46.6), (88, 30.7, 110, 46.6)],
        .lotus: [(36, 10.1, 49, 20.1), (39, 13.9, 54, 24.7), (40, 12.7, 57, 24.3), (41, 13.5, 57, 25.0)],
        .dahlia: [(36, 7.6, 58, 24.8), (41, 13.9, 65, 34.1), (43, 12.0, 68, 32.8), (45, 15.0, 72, 36.5)],
        .ranunculus: [(74, 15.2, 92, 27.2), (75, 17.0, 88, 27.0), (82, 18.7, 105, 32.1), (81, 18.1, 97, 29.5)],
        .anemone: [(62, 28.6, 76, 47.4), (65, 33.8, 82, 55.2), (67, 31.6, 88, 54.9), (65, 32.2, 84, 54.5)],
        .lily: [(11, 2.7, 18, 6.6), (11, 3.1, 18, 7.7), (12, 3.4, 20, 8.2), (11, 3.0, 19, 7.6)],
        .camellia: [(74, 30.9, 94, 50.4), (77, 36.2, 98, 55.8), (82, 35.6, 107, 57.7), (81, 37.0, 104, 57.7)],
        .cosmos: [(43, 14.9, 69, 43.3), (58, 30.4, 85, 61.2), (57, 25.4, 92, 60.8), (55, 25.5, 87, 59.7)],
    ]

    @Test(arguments: FlowerKind.allCases)
    func everyFlowerOutshinesTheOldOneWithoutBurningOut(_ kind: FlowerKind) {
        for (album, old) in zip(Self.albums, Self.before[kind]!) {
            let now = look(kind, album.colours), what = "\(kind) in \(album.name)"
            #expect(now.rest.all > old.rest, "\(what) at rest: \(old.rest) → \(now.rest.all)")
            #expect(now.beat.all > old.beat * 1.03, "\(what) on the beat: \(old.beat) → \(now.beat.all)")
            #expect(now.rest.round > old.restRound * 1.35, "the glow round \(what) at rest: \(old.restRound) → \(now.rest.round)")
            #expect(now.beat.round > old.beatRound * 1.25, "the glow round \(what) on the beat: \(old.beatRound) → \(now.beat.round)")
            #expect(now.beat.round - now.rest.round > (old.beatRound - old.restRound) * 1.05, "\(what) lights up more on the beat than it did: \(now)")
            #expect(now.beat.white < 0.23, "\(what) on the beat: \(now.beat.white) of it is white")
        }
    }

    /// The glow keeps its width against the flower, however many pixels it is drawn with; the app's view says how many.
    @MainActor @Test func theGlowIsAsWideOnEveryScreen() {
        let b = BloomScene()
        func width() -> CGFloat { b.frame(dt: 1 / 60); return b.cameraNode.camera!.bloomBlurRadius }
        b.setViewHeight(900); let small = width()
        b.setViewHeight(1800); let large = width()
        #expect(small > 5)
        #expect(abs(large - 2 * small) < 0.01, "\(small) → \(large)")
        let v = ZoomableSceneView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), options: nil)
        v.bloom = b
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: true)
        w.contentView = v
        func fits() -> Bool { v.layoutSubtreeIfNeeded(); return abs(width() - BloomScene.haloWidth * v.convertToBacking(v.bounds).height) < 0.01 }
        #expect(fits(), "in a new window")
        w.setContentSize(NSSize(width: 800, height: 600))
        #expect(fits(), "after a resize")
    }

    @Test func openBloomsKeepTheirLight() {
        func crowd(_ k: FlowerKind) -> Float {
            var g = FlowerGenome.from(title: "Smooth Operator"); g.forcedKind = k
            return FlowerNode.crowd(FlowerPlan.make(g))
        }
        #expect(crowd(.lily) == 0)
        #expect(crowd(.cosmos) < 0.1)
        #expect(crowd(.dahlia) < 0.4)             // many petals, but slender ones
        #expect(crowd(.rose) > 0.9)
        #expect(crowd(.peony) == 1)
    }

    /// Dark album colours still make a glowing flower, and stay the colour they are.
    @Test func everyColourIsMadeLightEnoughToGlow() {
        for c in [SIMD3<Float>(0.1, 0.02, 0.05), SIMD3(0.05, 0.1, 0.4), SIMD3(0.3, 0.9, 0.2), SIMD3(0.6, 0.6, 0.6)] {
            let l = FlowerNode.lifted(c)
            #expect(l.max() >= 0.9)
            for i in 0..<3 where c[i] == c.max() { #expect(l[i] == l.max() || abs(l[i] - l.max()) < 1e-4, "\(c) → \(l)") }
        }
    }
}

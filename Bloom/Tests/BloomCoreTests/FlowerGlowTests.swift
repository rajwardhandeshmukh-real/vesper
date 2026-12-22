import Testing
import Foundation
import SceneKit
@testable import BloomCore

/// The flower glows in every album's colours, and its words can still be made out when the beat is at its
/// brightest.
@Suite struct FlowerGlowTests {
    static let W = 700, H = 440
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
    /// backdrop behind it (0 … 255), and how much of it is plain white.
    private func look(_ kind: FlowerKind, _ palette: [RGB]) -> (rest: (light: Float, white: Float), beat: (light: Float, white: Float)) {
        let b = BloomScene()
        b.playsIntro = false
        var g = FlowerGenome.from(title: "Smooth Operator")
        g.forcedKind = kind
        b.show(genome: g, palette: palette)
        for _ in 0..<90 { b.frame(dt: 1 / 60) }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = b.scene; r.pointOfView = b.cameraNode
        let f = b.flower!
        func measure() -> (Float, Float) {
            for d in b.dragons { d.isHidden = true }
            f.isHidden = true; let back = pixels(r, b.time)
            f.isHidden = false; let px = pixels(r, b.time)
            // The box round the bloom, from where it is in the scene.
            let c = b.cameraNode.simdWorldTransform.inverse * SIMD4(f.simdConvertPosition(f.bloomFrame.centre, to: nil), 1)
            let th = tan(Float(18) * .pi / 180), half = Float(Self.H) / 2
            let x0 = Int(Float(Self.W) / 2 + c.x / (-c.z * th) * half), y0 = Int(half - c.y / (-c.z * th) * half)
            var light: Float = 0, white: Float = 0, n: Float = 0
            for y in max(y0 - 80, 0)..<min(y0 + 80, Self.H) { for x in max(x0 - 90, 0)..<min(x0 + 90, Self.W) {
                let i = (y * Self.W + x) * 4
                let p = SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2]))
                let q = SIMD3(Float(back[i]), Float(back[i + 1]), Float(back[i + 2]))
                light += max((p - q).max(), 0); n += 1
                if p.min() > 238 { white += 1 }
            } }
            return (light / n, white / n)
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
    /// The light each flower gave in version 1.2.0, measured the same way: (at rest, on a full beat) in each album.
    static let before: [FlowerKind: [(rest: Float, beat: Float)]] = [
        .rose: [(34, 65), (47, 89), (46, 80), (47, 91)],
        .peony: [(60, 112), (80, 141), (77, 135), (80, 149)],
        .lotus: [(32, 60), (41, 87), (41, 74), (44, 87)],
        .dahlia: [(23, 42), (29, 59), (31, 54), (31, 59)],
        .ranunculus: [(41, 76), (55, 85), (50, 90), (55, 92)],
        .anemone: [(34, 59), (42, 82), (41, 73), (48, 86)],
        .lily: [(7, 15), (9, 19), (9, 19), (10, 20)],
        .camellia: [(45, 83), (60, 119), (58, 102), (62, 118)],
        .cosmos: [(25, 43), (32, 59), (31, 52), (37, 63)],
    ]

    @Test(arguments: FlowerKind.allCases)
    func everyFlowerOutshinesTheOldOneWithoutBurningOut(_ kind: FlowerKind) {
        for (album, old) in zip(Self.albums, Self.before[kind]!) {
            let now = look(kind, album.colours), what = "\(kind) in \(album.name)"
            #expect(now.rest.light > old.rest * 1.15, "\(what) at rest: \(old.rest) → \(now.rest.light)")
            #expect(now.beat.light > old.beat * 0.97, "\(what) on the beat: \(old.beat) → \(now.beat.light)")
            #expect(now.beat.light > now.rest.light * 1.15, "\(what) lights up on the beat: \(now)")
            #expect(now.beat.white < 0.21, "\(what) on the beat: \(now.beat.white) of it is white")
        }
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

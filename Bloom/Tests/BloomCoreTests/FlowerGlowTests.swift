import Testing
import Foundation
import SceneKit
@testable import BloomCore

/// The flower glows in every album's colours, and its words can still be made out when the beat is at its
/// brightest.
@Suite struct FlowerGlowTests {
    /// The bloom's own light on screen: how bright it is over the backdrop, and how much of it is plain white.
    func look(_ kind: FlowerKind, _ palette: [RGB], beat: Bool) -> (light: Float, white: Float) {
        let b = BloomScene()
        b.playsIntro = false
        var g = FlowerGenome.from(title: "Smooth Operator")
        g.forcedKind = kind
        b.show(genome: g, palette: palette)
        for d in b.dragons { d.isHidden = true }
        for _ in 0..<90 { b.frame(dt: 1 / 60) }
        if beat { b.beat(strength: 1); for _ in 0..<6 { b.frame(dt: 1 / 60) } }
        for d in b.dragons { d.isHidden = true }
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        r.scene = b.scene; r.pointOfView = b.cameraNode
        let W = 700, H = 440
        let img = r.snapshot(atTime: Double(b.time), with: CGSize(width: W, height: H), antialiasingMode: .multisampling4X)
        let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        var px = [UInt8](repeating: 0, count: W * H * 4)
        let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        // The box round the bloom, from where it is in the scene.
        let f = b.flower!, c = b.cameraNode.simdWorldTransform.inverse * SIMD4(f.simdConvertPosition(f.bloomFrame.centre, to: nil), 1)
        let th = tan(Float(18) * .pi / 180), half = Float(H) / 2
        let x0 = Int(Float(W) / 2 + c.x / (-c.z * th) * half), y0 = Int(half - c.y / (-c.z * th) * half)
        var light: Float = 0, white: Float = 0, n: Float = 0
        for y in max(y0 - 80, 0)..<min(y0 + 80, H) { for x in max(x0 - 90, 0)..<min(x0 + 90, W) {
            let i = (y * W + x) * 4, p = SIMD3(Float(px[i]), Float(px[i + 1]), Float(px[i + 2]))
            light += p.max(); n += 1
            if p.min() > 238 { white += 1 }
        } }
        return (light / n, white / n)
    }

    static let pink = [RGB(hex: 0xC2185B), RGB(hex: 0xF8BBD0), RGB(hex: 0x4A148C)]
    static let green = [RGB(hex: 0x1DB88F), RGB(hex: 0x0E6B5C), RGB(hex: 0xBFF5E0)]
    static let blue = [RGB(hex: 0x1D3FB8), RGB(hex: 0x0A1A50), RGB(hex: 0x7A4FD0)]

    @Test(arguments: [FlowerKind.rose, .ranunculus, .peony, .cosmos])
    func aStrongBeatNeverBurnsTheBloomOutToWhite(_ kind: FlowerKind) {
        for (name, p) in [("pink", Self.pink), ("green", Self.green), ("blue", Self.blue)] {
            let rest = look(kind, p, beat: false), beat = look(kind, p, beat: true)
            #expect(beat.white < 0.12, "\(kind) in \(name): \(beat.white) of it is white on the beat")
            #expect(beat.light > rest.light * 1.05, "\(kind) in \(name) lights up on the beat: \(rest.light) → \(beat.light)")
        }
    }

    @Test func openBloomsKeepAllTheirLight() {
        func crowd(_ k: FlowerKind) -> Float {
            var g = FlowerGenome.from(title: "Smooth Operator"); g.forcedKind = k
            return FlowerNode.crowd(FlowerPlan.make(g))
        }
        #expect(crowd(.lily) == 0)
        #expect(crowd(.cosmos) == 0)
        #expect(crowd(.peony) == 1)
        #expect(crowd(.rose) > 0.6)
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

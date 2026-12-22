import Testing
import Foundation
import SceneKit
import Metal
@testable import BloomCore

/// The glow shaders stay inside what Metal defines: `pow` of a negative number, and `smoothstep` with
/// its edges the wrong way round, are undefined (with fast maths `pow(x < 0, y)` can give NaN, which the
/// bloom spreads over the whole frame). And the band of light and the burst really render.
@Suite struct GlowShaderTests {
    /// Every fragment shader the beat glow uses: the words, the small solid parts, the backdrop.
    func shaders() -> [String] {
        let image = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        let backdrop = BloomScene().cameraNode.childNodes.compactMap { $0.geometry?.firstMaterial }
        return ([WordTexture.glowMaterial(image), WordTexture.glowSolid(SIMD3(1, 1, 1), gain: 1)] + backdrop)
            .compactMap { $0.shaderModifiers?[.fragment] }
    }

    @Test func noNegativeNumberIsRaisedToAPower() {
        let all = shaders()
        #expect(all.count == 3)
        for s in all {
            var rest = Substring(s)
            while let r = rest.range(of: "pow(") {
                rest = rest[r.upperBound...]
                #expect(rest.hasPrefix("max("), "pow of what may be negative: pow(\(rest.prefix(40))")
            }
        }
    }

    @Test func smoothstepEdgesRunUpwards() throws {
        let edges = try Regex(#"smoothstep\(\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,"#)
        for s in shaders() {
            for m in s.matches(of: edges) {
                let a = Double(m.output[1].substring ?? "") ?? 0, b = Double(m.output[2].substring ?? "") ?? 0
                #expect(a < b, "smoothstep(\(a), \(b), …) has its edges the wrong way round")
            }
        }
    }

    /// Render the scene: a bar's band of light sweeping up the flower, then the burst. Neither may
    /// black out the frame (a NaN or a shader that fails to compile would), and the band brightens it.
    @Test func theBandOfLightAndTheBurstRender() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Band Of Light"), palette: Palette.fallback(seed: 9))
        let r = SCNRenderer(device: device, options: nil)
        r.scene = b.scene
        r.pointOfView = b.cameraNode
        var t = 0.0
        func frame() -> Double {
            t += 1 / 30
            b.frame(dt: 1 / 30)
            let img = r.snapshot(atTime: t, with: CGSize(width: 160, height: 100), antialiasingMode: .none)
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 0 }
            let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var sum = 0.0
            for i in 0..<(cg.width * cg.height) { sum += Double(p[i * 4]) + Double(p[i * 4 + 1]) + Double(p[i * 4 + 2]) }
            return sum / Double(cg.width * cg.height * 3)
        }
        for _ in 0..<90 { _ = frame() }                 // the flower has grown in
        let calm = frame()
        #expect(calm > 4, "the scene draws: \(calm)")
        b.beat(strength: 1)                             // the first beat by hand is a bar's: the band sweeps up
        var darkest = Double.infinity, brightest = 0.0
        for _ in 0..<20 { let v = frame(); darkest = min(darkest, v); brightest = max(brightest, v) }
        #expect(darkest > calm * 0.8, "the band never blacks out the frame: \(darkest) vs \(calm)")
        #expect(brightest > calm * 1.05, "the band lights it up: \(brightest) vs \(calm)")
        for _ in 0..<60 { _ = frame() }
        b.drop()                                        // the burst
        darkest = .infinity
        for _ in 0..<30 { darkest = min(darkest, frame()) }
        #expect(darkest > calm * 0.8, "the burst never blacks out the frame: \(darkest) vs \(calm)")
    }
}

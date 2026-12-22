import Testing
import Foundation
import SceneKit
import AppKit
@testable import BloomCore

@Suite struct ZoomTests {
    let aspect: Float = 1400 / 860

    /// Where a world point lands on screen (−1…1, y up).
    func screen(_ b: BloomScene, _ p: SIMD3<Float>) -> SIMD2<Float> {
        let c = b.cameraNode.simdWorldTransform.inverse * SIMD4(p, 1)
        let th = tan(Float(b.cameraNode.camera!.fieldOfView) * .pi / 360)
        return SIMD2(c.x / (-c.z * th * aspect), c.y / (-c.z * th))
    }

    func grown() -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Zoom Test"), palette: Palette.fallback(seed: 5))
        for _ in 0..<120 { b.frame(dt: 1 / 30) }
        return b
    }

    @Test func zoomsTowardsThePointerAndKeepsItThere() {
        let b = grown()
        let head = b.flowerHeadPosition!
        let at = screen(b, head)
        let before = simd_distance(b.cameraNode.simdWorldPosition, head)
        for d in b.dragons { d.isHidden = true }            // aim at the flower, not a passing dragon
        b.zoom(by: 3, at: at, aspect: aspect)
        for _ in 0..<60 { b.frame(dt: 1 / 30) }
        let after = simd_distance(b.cameraNode.simdWorldPosition, b.flowerHeadPosition!)
        #expect(after < before * 0.5)
        #expect(simd_distance(screen(b, b.flowerHeadPosition!), at) < 0.2)   // the bloom stayed under the pointer
        b.resetView()
        for _ in 0..<90 { b.frame(dt: 1 / 30) }
        #expect(abs(simd_distance(b.cameraNode.simdWorldPosition, b.flowerHeadPosition!) - before) < 0.3)
        #expect(!b.isZoomed)
    }

    @Test func zoomingOnADragonFollowsIt() {
        let b = grown()
        let d = b.dragons[0]
        b.zoom(by: 4, at: screen(b, d.headWorld), aspect: aspect)
        let start = d.headWorld
        for _ in 0..<75 { b.frame(dt: 1 / 30) }              // it flies on for 2.5 s
        #expect(simd_distance(d.headWorld, start) > 0.5)
        let s = screen(b, d.bodyWorld(0))
        #expect(abs(s.x) < 0.75 && abs(s.y) < 0.75, "the dragon left the view: \(s)")
    }

    @Test func panOnlyMovesWhenZoomedIn() {
        let b = grown()
        let p0 = b.cameraNode.simdWorldPosition
        b.pan(by: SIMD2(0.5, 0), aspect: aspect)
        for _ in 0..<30 { b.frame(dt: 1 / 30) }
        #expect(simd_distance(b.cameraNode.simdWorldPosition, p0) < 0.2)       // the normal view stays put
    }

    @MainActor @Test func mouseWheelOnTheViewZooms() throws {
        let b = grown()
        let v = ZoomableSceneView(frame: NSRect(x: 0, y: 0, width: 1400, height: 860), options: nil)
        v.bloom = b
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 4, wheel2: 0, wheel3: 0))
        cg.location = CGPoint(x: 900, y: 300)
        let e = try #require(NSEvent(cgEvent: cg))
        v.scrollWheel(with: e)
        b.frame(dt: 1 / 30)
        #expect(b.isZoomed)
    }

    /// The Recenter button shows while the view is zoomed in, and pressing it brings the normal view back.
    @MainActor @Test func theRecenterButtonComesAndGoesWithTheZoom() async throws {
        let model = NowPlayingModel(), b = model.scene
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Zoom Test"), palette: Palette.fallback(seed: 5))
        func run(_ frames: Int) async throws {
            for _ in 0..<frames { b.frame(dt: 1 / 30) }
            try await Task.sleep(for: .milliseconds(30))               // the scene tells the screen on the main thread
        }
        try await run(60)
        let home = b.cameraNode.simdWorldTransform
        #expect(!model.zoomed)
        b.zoom(by: 3, at: .zero, aspect: 1400 / 860)
        try await run(30)
        #expect(model.zoomed)
        b.resetView()
        try await run(2)
        #expect(!model.zoomed, "it goes as soon as the view is on its way back")
        try await run(150)
        #expect(simd_distance(b.cameraNode.simdWorldTransform.columns.3, home.columns.3) < 0.15)
    }
}

@Suite struct TapAndRideTests {
    let aspect: Float = 1400 / 860

    func screen(_ b: BloomScene, _ p: SIMD3<Float>) -> SIMD2<Float> {
        let c = b.cameraNode.simdWorldTransform.inverse * SIMD4(p, 1)
        let th = tan(Float(b.cameraNode.camera!.fieldOfView) * .pi / 360)
        return SIMD2(c.x / (-c.z * th * aspect), c.y / (-c.z * th))
    }

    func grown() -> BloomScene {
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Tap Test"), palette: Palette.fallback(seed: 9))
        for _ in 0..<120 { b.frame(dt: 1 / 30) }
        return b
    }

    func tap(_ b: BloomScene, _ at: SIMD2<Float>) async -> BloomScene.Tapped {
        await withCheckedContinuation { k in
            b.tap(at: at, aspect: aspect) { k.resume(returning: $0) }
            b.frame(dt: 1 / 30)
        }
    }

    @Test func clickingTheFlowerFindsIt() async {
        let b = grown()
        for d in b.dragons { d.isHidden = true }
        #expect(await tap(b, screen(b, b.flowerHeadPosition!)) == .flower)
        #expect(await tap(b, SIMD2(-0.97, 0.95)) == .nothing)
        #expect(!b.isRiding)
    }

    @Test func clickingADragonRidesItAndResetComesBack() async {
        let b = grown()
        let home = b.cameraNode.simdWorldPosition
        let d = b.dragons[1]
        #expect(await tap(b, screen(b, d.headWorld)) == .dragon)
        #expect(b.isRiding && b.isZoomed)
        for _ in 0..<90 { b.frame(dt: 1 / 30) }
        let cam = b.cameraNode.simdWorldPosition
        // Circling with the dragon: on its side of the flower, at its bearing round it…
        let centre = b.flowerHeadPosition!
        func bearing(_ p: SIMD3<Float>) -> SIMD2<Float> { simd_normalize(SIMD2(p.x - centre.x, p.z - centre.z)) }
        #expect(simd_dot(bearing(cam), bearing(d.headWorld)) > 0.97, "the camera should fly with the dragon")
        // …looking straight at the flower, through the dragon's eyes (it has faded away).
        let look = simd_normalize(b.cameraNode.simdConvertVector(SIMD3(0, 0, -1), to: nil))
        #expect(simd_dot(look, simd_normalize(centre - cam)) > 0.97)
        #expect(d.fade < 0.01)
        b.resetView()
        for _ in 0..<120 { b.frame(dt: 1 / 30) }
        #expect(!b.isRiding && !b.isZoomed)
        #expect(simd_distance(b.cameraNode.simdWorldPosition, home) < 1.0)
        #expect(abs(b.cameraNode.camera!.fieldOfView - 36) < 0.01)
    }

    @Test func zoomingOutLeavesTheRide() {
        let b = grown()
        b.ride(dragon: 0)
        for _ in 0..<40 { b.frame(dt: 1 / 30) }
        #expect(b.isRiding)
        b.zoom(by: 0.8, at: .zero, aspect: aspect)
        b.frame(dt: 1 / 30)
        #expect(!b.isRiding)
    }
}

@Suite struct AlbumColourTests {
    func image(_ draw: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(data: nil, width: 120, height: 120, bitsPerComponent: 8, bytesPerRow: 480,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx)
        return ctx.makeImage()!
    }

    @Test func aSmallRedStickerOnAWhiteCoverKeepsItsRed() {
        let img = image { c in
            c.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.97, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
            c.setFillColor(CGColor(srgbRed: 0.45, green: 0.45, blue: 0.47, alpha: 1)); c.fill(CGRect(x: 20, y: 20, width: 70, height: 70))
            c.setFillColor(CGColor(srgbRed: 1, green: 0.1, blue: 0.05, alpha: 1)); c.fill(CGRect(x: 92, y: 40, width: 26, height: 30))
        }
        let pal = Palette.extract(from: img)
        #expect(pal.contains { $0.r > 0.85 && $0.g < 0.25 && $0.b < 0.25 }, "palette: \(pal)")
        // The backdrop: a gradient from the cover's grey-white into its red — nothing that isn't on the cover.
        let bg = BloomScene.backdropColors(pal)
        #expect(bg.count == 2)
        #expect(bg[0].hsb.s < 0.1)
        #expect(bg[1].hsb.s > 0.6 && (bg[1].hsb.h < 0.06 || bg[1].hsb.h > 0.94))
        #expect(bg[0].hsb.b > 0.05 && bg[0].hsb.b < 0.25)        // the white stays a quiet grey
        #expect(bg[1].hsb.b > 0.3 && bg[1].hsb.b <= 0.5)          // the red is rich, yet darker than the words
        #expect(bg[1].hsb.s >= pal.first { $0.r > 0.85 && $0.g < 0.25 }!.hsb.s - 0.01)   // and at least as vivid
    }

    @Test func aGreyCoverGivesAGreyBackdrop() {
        let img = image { c in
            c.setFillColor(CGColor(gray: 0.8, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
            c.setFillColor(CGColor(gray: 0.3, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 60, height: 120))
        }
        let bg = BloomScene.backdropColors(Palette.extract(from: img))
        #expect(bg.allSatisfy { $0.hsb.s < 0.1 })
        #expect(abs(bg[0].hsb.b - bg[1].hsb.b) > 0.03, "two greys, so the gradient shows: \(bg)")
    }

    @Test func theTwoMostDominantColoursMakeTheGradient() {
        let img = image { c in
            c.setFillColor(CGColor(srgbRed: 0.1, green: 0.25, blue: 0.75, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
            c.setFillColor(CGColor(srgbRed: 0.95, green: 0.55, blue: 0.1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 120, height: 44))
            c.setFillColor(CGColor(srgbRed: 0.2, green: 0.8, blue: 0.3, alpha: 1)); c.fill(CGRect(x: 50, y: 60, width: 10, height: 10))
        }
        let bg = BloomScene.backdropColors(Palette.extract(from: img))
        #expect(bg.count == 2)
        #expect(abs(bg[0].hsb.h - 0.62) < 0.05, "blue first: \(bg[0].hsb)")
        #expect(abs(bg[1].hsb.h - 0.08) < 0.05, "then orange: \(bg[1].hsb)")
    }
}

import Testing
import Foundation
import SceneKit
import Metal
@testable import BloomCore

/// A new song arrives while the dragons are still breathing fire: the scene swaps in new dragons, and
/// the old flames must die out without SceneKit touching a dragon that is gone (it crashed the app).
@Suite struct FireSwapTests {
    @Test func newDragonsWhileTheOldOnesBreatheFire() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let b = BloomScene()
        b.playsIntro = false
        b.show(genome: FlowerGenome.from(title: "Pink And White"), palette: Palette.fallback(seed: 2))
        let r = SCNRenderer(device: device, options: nil)
        r.scene = b.scene
        r.pointOfView = b.cameraNode
        r.isPlaying = true                  // as the app's view: particles are simulated
        // As in the app: the scene moves on from inside SceneKit's own per-frame update.
        let driver = Ticker(scene: b)
        r.delegate = driver
        var t = 0.0
        func frames(_ seconds: Double) {
            for _ in 0..<Int(seconds * 30) {
                t += 1 / 30
                _ = r.snapshot(atTime: t, with: CGSize(width: 96, height: 64), antialiasingMode: .none)
            }
        }
        func burning(_ n: SCNNode) -> Bool {
            var any = false
            n.enumerateHierarchy { c, _ in if !(c.particleSystems ?? []).isEmpty { any = true } }
            return any
        }
        frames(1)
        b.playFinale()                      // each dragon breathes in turn, then all three together
        frames(3.6)                         // the last, shared breath has just begun
        #expect(b.firesBreathed >= 4)
        // The flames belong to the scene's own fire nodes, never to a dragon that can be replaced.
        #expect(b.flames.contains(where: burning))
        #expect(!b.dragons.contains(where: burning))
        let fires = b.flames.map(ObjectIdentifier.init)
        weak var old = b.dragons[0]
        b.show(genome: FlowerGenome.from(title: "All Of The Lights"), palette: Palette.fallback(seed: 7))
        frames(0.5)
        #expect(old == nil, "the old dragons are gone")
        #expect(b.flames.map(ObjectIdentifier.init) == fires && b.flames.allSatisfy { $0.parent != nil },
                "the fire carries on from the same nodes, still in the scene")
        // And each fire stays at its new dragon's mouth.
        for (f, d) in zip(b.flames, b.dragons) {
            #expect(simd_distance(f.simdWorldPosition, SIMD3(d.mouthWorld.columns.3.x, d.mouthWorld.columns.3.y, d.mouthWorld.columns.3.z)) < 0.05)
        }
        frames(6)                           // the flames burn out and are cleared away
        #expect(b.dragons.allSatisfy { $0.hasWords })
    }
}

final class Ticker: NSObject, SCNSceneRendererDelegate {
    let scene: BloomScene
    init(scene: BloomScene) { self.scene = scene }
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) { scene.tick(dt: 1 / 30) }
}

import Testing
import Foundation
@testable import BloomCore

/// The app opens on "Vesper" over glass; the flower and the dragons wait, then form.
@Suite struct LaunchSplashTests {
    @Test func theDragonsArriveWithTheFlowerAfterTheSplash() {
        let b = BloomScene()
        b.holdIntro()
        let g = FlowerGenome.from(title: "After The Glass")
        b.show(genome: g, palette: Palette.fallback(seed: 4))      // the song's flower (with its dragons)
        b.show(genome: g, palette: Palette.fallback(seed: 9))      // recoloured as the artwork arrives
        for _ in 0..<180 { b.frame(dt: 1 / 60) }
        #expect(b.dragons.allSatisfy { $0.isHidden }, "nothing shows while the splash is up")
        b.beginIntro()
        for _ in 0..<720 { b.frame(dt: 1 / 60) }
        #expect(b.dragons.allSatisfy { $0.hasWords }, "the dragons kept the title's words")
        #expect(b.dragons.allSatisfy { !$0.isHidden }, "and they flew in")
    }
}

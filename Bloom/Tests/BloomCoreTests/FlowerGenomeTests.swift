import Testing
@testable import BloomCore

@Suite struct FlowerGenomeTests {
    @Test func sameTitleSameFlower() {
        let a = FlowerGenome.from(title: "Blinding Lights")
        let b = FlowerGenome.from(title: "Blinding Lights")
        #expect(a == b)
        #expect(a != FlowerGenome.from(title: "Yellow"))
    }

    @Test func cleansSuffixes() {
        #expect(FlowerGenome.cleanTitle("Song (feat. X) - Remastered 2011") == "Song")
        #expect(FlowerGenome.cleanTitle("Hello [Live]") == "Hello")
        #expect(FlowerGenome.cleanTitle("  Yellow  ") == "Yellow")
    }

    @Test func wordsBecomeRings() {
        let g = FlowerGenome.from(title: "Here Comes The Sun")
        #expect(g.rings.count == 4)
        #expect(g.rings[0].petalCount == 4)   // "Here"
        #expect(g.rings[1].petalCount == 5)   // "Comes"
        #expect(g.rings[2].petalCount == 3)   // "The"
    }

    @Test(arguments: ["", "🌸", "दिल", "a", "Yellow", "!!!", "夜に駆ける",
                      String(repeating: "word ", count: 30)])
    func anyTitleGivesValidFlower(_ title: String) {
        let g = FlowerGenome.from(title: title)
        #expect((3...6).contains(g.rings.count))
        for r in g.rings {
            #expect((3...12).contains(r.petalCount))
            #expect(r.length > 0 && r.width > 0)
            #expect(r.length.isFinite && r.curl.isFinite && r.tilt.isFinite)
        }
        #expect((5...14).contains(g.filamentCount))
        #expect(!g.glyphs.isEmpty)
    }
}

import Testing
import Foundation
@testable import BloomCore

@Suite struct WordTimingTests {
    let yaml = """
    version: 1
    lines:
      - text: 'I don''t mind'
        start_ms: 12000
        end_ms: 14500
        words:
          - text: 'I'
            start_ms: 12000
          - text: "don't"
            start_ms: 12300
            end_ms: 12800
          - text: mind
            start_ms: 13100
      - text: Second line
        start_ms: 16000
        words:
          - text: Second
            start_ms: 16000
          - text: line
            start_ms: 16600
    """

    @Test func readsLinesAndWordsWithEveryQuoteStyle() {
        let lines = LyricsFile.parse(yaml)
        #expect(lines.count == 2)
        #expect(lines[0].text == "I don't mind")
        #expect(lines[0].time == 12)
        #expect(lines[0].end == 14.5)
        #expect(lines[0].words.map(\.text) == ["I", "don't", "mind"])
        #expect(lines[0].words.map(\.time) == [12, 12.3, 13.1])
        #expect(lines[0].words[1].end == 12.8)
        #expect(lines[1].words.map(\.text) == ["Second", "line"])
    }

    @Test func estimatesWordTimesWhenOnlyLinesAreTimed() {
        let timed = LRC.timed(LRC.parse("[00:10.00]one two three\n[00:20.00]\n[00:22.00]last"))
        #expect(timed.count == 2)                                  // the empty gap line is dropped
        let w = timed[0].words
        #expect(w.map(\.text) == ["one", "two", "three"])
        #expect(w[0].time == 10)
        #expect(zip(w, w.dropFirst()).allSatisfy { $0.time < $1.time })
        #expect(w.last!.time < 12.5)                               // sung at a natural pace, not spread to 20 s
        #expect(timed[0].end != nil)
    }

    @Test func syllablesJoinIntoWholeWords() {
        let y = """
        lines:
        - text: "long enough "
          start_ms: 31500
          words:
          - text: "long "
            start_ms: 31500
          - text: "e"
            start_ms: 31840
          - text: "nough "
            start_ms: 32000
            end_ms: 32500
        """
        let w = LyricsFile.parse(y)[0].words
        #expect(w.map(\.text) == ["long", "enough"])
        #expect(w[1].time == 31.84)
        #expect(w[1].end == 32.5)
    }

    @Test func keepsRealWordTimes() {
        let lines = LRC.timed(LyricsFile.parse(yaml))
        #expect(lines[0].words.map(\.time) == [12, 12.3, 13.1])
    }

    @Test func oldSavedSongsWithoutWordsStillDecode() throws {
        let json = #"[{"time": 3.5, "text": "hello there"}]"#
        let lines = try JSONDecoder().decode([LyricLine].self, from: Data(json.utf8))
        #expect(lines[0].text == "hello there")
        #expect(lines[0].words.isEmpty)
        #expect(LRC.timed(lines)[0].words.count == 2)
    }
}

@Suite struct FlowerVarietyTests {
    @Test func titlesSpreadAcrossManyKinds() {
        let titles = ["Die For You", "Heat Waves", "Anti-Hero", "Location", "Peaches", "Ivy",
                      "Watermelon Sugar", "As It Was", "Flowers", "Blinding Lights", "Yellow", "Starboy"]
        let kinds = Set(titles.map { FlowerGenome.from(title: $0).kind })
        #expect(kinds.count >= 7)
    }

    @Test func backToBackSongsNeverGrowTheSameKind() {
        var previous: FlowerKind? = nil
        for t in ["Starboy", "Here Comes The Sun", "Blinding Lights", "Yellow", "Watermelon Sugar", "Dreams"] {
            let g = FlowerGenome.from(title: t).avoiding(previous)
            #expect(g.kind != previous)
            previous = g.kind
        }
    }

    @Test func everyKindBuildsAPlan() {
        for k in FlowerKind.allCases {
            var g = FlowerGenome.from(title: "Test \(k.rawValue)")
            g.forcedKind = k
            let plan = FlowerPlan.make(g)
            #expect(plan.kind == k)
            #expect(plan.petals.count >= 6)
        }
    }
}

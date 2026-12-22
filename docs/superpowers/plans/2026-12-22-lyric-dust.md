# Lyric dust Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a said lyric line's letters break into glowing specks that float up and fade, in place of falling like petals.

**Architecture:** `LyricLook.state` stops moving a leaving letter and reports how far it has gone (`away`); a new pure `LyricLook.dust` gives that letter's specks. `SungTextRenderer` draws every leaving letter's specks in one layer with one glow, between the glow and the letters.

**Tech Stack:** Swift 6.3, SwiftUI `TextRenderer` and `GraphicsContext`, swift-testing.

**Spec:** `docs/superpowers/specs/2026-12-22-lyric-dust-design.md`

## Global Constraints

- Leaving timing unchanged: `LyricStage.leave` 0.9 s a letter, `leaveSpread` up to 0.3 s, in sung order.
- About 6 specks a letter, starting inside it, rising 0.6–1.3 em, drifting at most about 0.35 em sideways.
- The ride ring (`LyricRing`) is not changed.
- No real song lyrics in code, tests or stills. Builds and test runs use `/private/tmp/claude-501/s/825670669362/scratchpad/bb`.
- Live 60 fps on the user's Mac.

## Review Focus

- Dust drawn outside the text's drawing area is clipped: the renderer's `displayPadding` must cover the rise for the loudest (1.32×) words.
- A letter whose opacity reached 0 must still draw its dust (the renderer skips letters at opacity 0 today).
- Seeking back into a leaving line gives the same dust (pure function of time).
- Lines with no word timing and the second voice also turn to dust, in their own colour.
- Cost: no shadow filter per speck.

---

### Task 1: Leaving letters turn to dust (`LyricLook`)

**Files:**
- Modify: `Bloom/Sources/BloomCore/UI/LyricLook.swift`
- Modify: `Bloom/Sources/BloomCore/UI/Views.swift` (only what stops compiling: the removed `dx`, `turn`, `fall`)
- Test: `Bloom/Tests/BloomCoreTests/LyricLookTests.swift`

**Interfaces:**
- Produces: `LetterState.away: Double` (0 whole … 1 gone); `LetterState` loses `dx` and `turn`.
- Produces: `struct Speck: Equatable { var x, y, radius, opacity: Double }` (x, y in ems from the letter box's top left; radius in ems).
- Produces: `static func dust(_ lt: LetterTime, away: Double, width: Double) -> [Speck]` (`width` is the letter box's width in ems; empty at `away` 0).
- Produces: `LyricLook.dustRiseMost` (the most a speck rises, in ems) for the renderer's padding.

- [ ] **Step 1: Write the failing tests.** Replace `saidLettersFallAndFadeFully` with `saidLettersBreakIntoDustAndFade`: over the leave, opacity changes ≤ 0.08 a frame, `dy` stays 0, opacity 0 at `exitAt + spread + leave`, `away` rises 0 → 1, and the letter has faded below 0.05 while `away` < 0.7. Add `theDustFloatsUpAndFades`: 6 specks; empty at `away` 0; at 0.8 every speck is higher (smaller y) than at 0.3 and has risen at most `dustRiseMost`; all opacities 0 at `away` 1; some speck > 0.5 at 0.5. Add `eachLetterHasItsOwnSteadyDust`: two letters' dust differ; one letter's dust is the same twice; at `away` 0.02 specks sit inside the letter (x in −0.05…width + 0.05, y in 0.3…1.0). Keep the old order check (they go in the order sung).
- [ ] **Step 2: Run** `./scripts/test.sh --filter LyricLookTests` from `Bloom/`. Expected: FAIL to compile (`away`, `dust`, `dustRiseMost` missing).
- [ ] **Step 3: Implement.** A leaving letter: no sideways move, fall or turn; opacity `inAmount × (1 − smooth(away × 1.7))`; swell × (1 − 0.18 × away); blur adds 2 × away. Specks seeded by `lt.order` and their index with `hash`: start x anywhere across the letter, y 0.35–0.9 em; each starts after its own delay (up to 0.25 of the leave), eases out as it rises 0.6–1.3 em and drifts ±0.35 em; opacity `sin(π u)`; radius about 0.045 em, shrinking a little as it goes.
- [ ] **Step 4: Run** the same filter. Expected: PASS, with `LyricRenderTests` still passing.
- [ ] **Step 5: Commit** `Lyrics: a said letter breaks into dust, not falling`.

### Task 2: Draw the glowing dust (`SungTextRenderer`), stills, docs

**Files:**
- Modify: `Bloom/Sources/BloomCore/UI/Views.swift` (`SungTextRenderer`, `LyricLineView.voice`)
- Modify: `Bloom/Sources/BloomPreview/main.swift` (`--lyrics` block only: a mid-dust shot)
- Modify: `docs/design.md` (the lyrics' leaving)
- Test: `Bloom/Tests/BloomCoreTests/LyricLookTests.swift` (`LyricRenderTests`)

**Interfaces:**
- Consumes: Task 1's `away`, `dust`, `dustRiseMost`.
- Produces: `SungTextRenderer.size: CGFloat` (the voice's base font size, for the padding).

- [ ] **Step 1: Write the failing test** `aSaidLineBreaksIntoGlowingDust`: "NO" (sung 10–10.5) in a 900 × 400 view padded 150 at the top, glow pure red, `exitAt` 13. Reddish pixels at 13.45 (mid-leave) number > 60, and most of them sit above the top of the letters (the first bright row of the same line at 12.5); at 12.5 there are fewer than 10.
- [ ] **Step 2: Run** `./scripts/test.sh --filter aSaidLineBreaksIntoGlowingDust`. Expected: FAIL (no dust drawn).
- [ ] **Step 3: Implement.** In `draw`, between the glow pass and the letters: only while some letter is leaving (`exitAt < time < exitAt + spread + leave`), one `drawLayer` with one album-colour shadow (about 0.12 em of the base size), in which every leaving letter's specks are filled as small circles in the glow colour lifted towards white, at the letter's place and swell. The top of `displayPadding` covers `dustRiseMost` of the loudest size; the bottom keeps room for rising in.
- [ ] **Step 4: Run** `./scripts/test.sh --filter "LyricLookTests|LyricRenderTests"`. Expected: PASS.
- [ ] **Step 5: Stills.** Build `BloomPreview` (release), render `--lyrics`, check the dust shots by eye: visible, in album colour, not cut off, not confetti. Time a cold render mid-dust against before (the old 4.5 ms a line).
- [ ] **Step 6: Docs and commit.** Replace the petal fall in `docs/design.md`. Commit `Lyrics: draw the dust, glowing in the album colour`.

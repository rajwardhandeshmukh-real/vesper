# Lyric drift Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** a said lyric line's letters drift up, swell, flare in the album colour and melt into light, in place of breaking into dust.

**Architecture:** `LyricLook.state` reports a going letter's `lift` (ems up) and fades and blurs it; `LyricLook.flare(away)` gives its flare and `LyricLook.grow(away)` its swell, both applied only by `SungTextRenderer`, so the ride ring (which reads `state`'s fill, glow, swell and spread) is unchanged. The dust code (`Speck`, `LyricLook.dust`, `SungTextRenderer.dust`) is removed.

**Tech Stack:** Swift 6.3, SwiftUI `TextRenderer`, swift-testing.

**Spec:** `docs/superpowers/specs/2026-12-22-lyric-drift-design.md`

## Global Constraints

- Leaving timing unchanged: `LyricStage.leave` 0.9 s a letter, `leaveSpread` up to 0.3 s, in sung order.
- Lift about 0.6 em, swell to about 1.08, flare nearly full early and gone by two thirds of the way.
- The ride ring is unchanged: `state(...).swell` and `.glow` stay as they are while going (`aGoingLetterKeepsItsSwell` stays).
- No real lyrics anywhere. Builds and tests use `/private/tmp/claude-501/s/825670669362/scratchpad/bb`.
- Live 60 fps.

## Review Focus

- The drift and the flare's glow must not be clipped at the top: `displayPadding` covers the lift of the loudest (1.32×) words plus the glow.
- The flare must not light letters the singer never reached (`fill` 0), and must fade with the letter.
- The second voice and lines without word timing drift and flare too, in their own colour.
- Seeking back into a going line gives the same picture (pure function of time).
- Nothing still refers to the dust after it is removed.

---

### Task 1: Going letters drift up and flare (`LyricLook`)

**Files:** Modify `Bloom/Sources/BloomCore/UI/LyricLook.swift`; test `Bloom/Tests/BloomCoreTests/LyricLookTests.swift`.

**Interfaces:** Produces `LetterState.lift: Double` (ems); `static func flare(_ away: Double) -> Double` (0 … 0.95); `static func grow(_ away: Double) -> Double` (1 … about 1.08); `LyricLook.driftUp` (ems). Removes `Speck`, `dust`, the dust constants.

- [ ] **Step 1: Failing tests.** Replace `saidLettersBreakIntoDustAndFade`, `theDustFloatsUpAndFades` and `eachLetterHasItsOwnSteadyDust` with `saidLettersDriftUpAndFade` (opacity changes ≤ 0.08 a frame and reaches 0 at `exitAt + spread + leave`; `lift` never falls and ends at `driftUp`; `dy` stays 0; order kept) and `theFlareComesEarlyAndGoes` (`flare(0)` = 0, the most over 0…1 is ≥ 0.9 and comes before `away` 0.45, `flare` is 0 from 2/3 on; `grow(0)` = 1, `grow(1)` within 1.06…1.1). Keep `aGoingLetterKeepsItsSwell`, and add that `state(...).glow` while going equals the glow without going (the ring's glow is unchanged).
- [ ] **Step 2: Run** `./scripts/test.sh --filter LyricLookTests` from `Bloom/`. Expected: fail to compile (`lift`, `flare`, `grow`, `driftUp`).
- [ ] **Step 3: Implement.** Going: opacity `inAmount × (1 − away)`; blur adds about 7 × away; `lift` = `driftUp × away`; `flare` = 0.95 × sin(π × min(away × 1.5, 1)); `grow` = 1 + 0.08 × away.
- [ ] **Step 4: Run** the same filter (look and render suites). Expected: PASS except the dust render test, which Task 2 replaces.
- [ ] **Step 5: Commit** `Lyrics: a said letter drifts up into light, not dust`.

### Task 2: Draw the drift and the flare; take out the dust (`SungTextRenderer`), stills, docs

**Files:** Modify `Bloom/Sources/BloomCore/UI/Views.swift`, `Bloom/Sources/BloomPreview/main.swift` (`--lyrics` moment names only), `docs/design.md`; test `LyricRenderTests`.

- [ ] **Step 1: Failing test** `aSaidLineDriftsUpIntoLight` (replacing `aSaidLineBreaksIntoGlowingDust`): "NO" sung 10–10.5, glow pure red, `exitAt` 13, padded 150 at the top. At 12.5 fewer than 10 reddish pixels; at 13.3 more than 60, and the first bright row is above the first bright row at 12.5.
- [ ] **Step 2: Run** it. Expected: FAIL (no flare, no lift drawn).
- [ ] **Step 3: Implement.** In `letters`: translate up by `lift × em`, scale by `swell × grow(away)`, glow with `max(glow, flare(away))` in the glow pass for letters that were lit. Remove `dust(_:in:)`. `displayPadding` top covers `(driftUp + 0.5) × loudest × size`.
- [ ] **Step 4: Run** `./scripts/test.sh --filter "LyricLookTests|LyricRenderTests"`. Expected: PASS.
- [ ] **Step 5: Stills** (`--lyrics`, the going moments renamed `5_going_*`, `7_going`) and a cold render timing; check by eye that the flare shows, nothing is cut off, it isn't a flash.
- [ ] **Step 6: Docs and commit.** `docs/design.md` describes the drift. Commit `Lyrics: draw the drift and the flare; the dust is taken out`.

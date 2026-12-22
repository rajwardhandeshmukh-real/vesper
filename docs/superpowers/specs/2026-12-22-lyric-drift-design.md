# Lyrics drift up into light (short design)

**Why:** after the glowing dust (sketch C) was built and installed, the user chose sketch A instead:
"Go with A: drift up into light". This replaces the dust (`2026-12-22-lyric-dust-design.md`), which
stays in git history.

**What they see:** once a line has been said, its letters go one after another in the order they were
sung, as before. Each letter keeps moving the way it came in: it drifts up a little, swells slightly,
flares once in the album's colour (the second voice in its own), then softens and melts into light as
it fades. The next line rises in from below while the old one drifts up and away.

**Approaches:** the three sketches, A drift up into light, B light drains out, C glowing dust. C was
built first; the user then picked A, my original recommendation, for flowing one way (in from below,
out above) and ending on a glow.

**Goals:** the flare is clearly visible in album colours; the drift is calm and reads as one motion with
the rise-in; nothing is cut off; it stays a function of the song's position.

**Non-goals:** the timing of going is unchanged (0.9 s a letter, spread over up to 0.3 s); the
dragon-ride ring keeps its own slide out, with no drift, swell or flare.

**Anti-goals:** letters vanishing halfway; a flare so bright it reads as a flash; a frame rate below 60.

**Decided (from the sketch):** a letter rises about 0.6 of its font size as it goes, swells to about
108%, blurs softly and fades out by the end of its 0.9 s; its glow flares to nearly full early in going
and is gone by two thirds of the way.

**Left to the builder:** exact easing and blur, and the size of the drawing area for the drift.

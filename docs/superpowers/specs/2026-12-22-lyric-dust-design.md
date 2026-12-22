# Lyrics leave as glowing dust (short design)

**Why:** the user loved the new lyrics but not the way a said line went: each letter fell about 30 points
like a petal, swaying and tilting. They asked for "something better". Of three sketches, they chose C,
glowing dust.

**What they see:** once a line has been said, its letters go one after another in the order they were
sung, as before. Each letter no longer falls. It shrinks a little, softens and fades where it stands,
and breaks into a few tiny specks of light in the album's colour. The specks float up and a little
sideways, each its own way, and fade out. The second voice's letters do the same, in its colour.

**Approaches** (sketched as looping mock-ups, the user picked C):
- A. Drift up into light: letters float up, flare once and melt. My pick, for flowing the same way as
  the rise-in.
- B. Light drains out: letters stay put, the colour runs back out, then the line melts. The quietest.
- C. Glowing dust (chosen): letters break into glowing specks that float up and fade, like the flower
  forming from particles at launch. The most striking; the most drawing.

**Goals:** the dust is clearly visible and glows in album colours; it reads as the letter turning into
light, not as a separate effect. Each letter's dust is its own and steady (the same at the same moment,
so seeking and stills are stable). Everything stays a function of the song's position.

**Non-goals:** the dragon-ride ring keeps its own slide in and out (it never dropped letters). Timing of
when a line goes is unchanged (the same 0.9 s a letter, spread over up to 0.3 s), so the line staging,
the quiet-part dots and the second voice's timing stay as they are.

**Anti-goals:** letters vanishing halfway, or dust cut off at the edge of the text; a frame rate below 60
on the user's Mac; dust that looks like confetti (big, many or many-coloured).

**Decided:** about 6 specks a letter, starting inside the letter, rising about 0.6 to 1.3 times the font
size and drifting up to about a third of it sideways, slowing as they go; each fades in and out over the
letter's 0.9 s. The letter itself is gone a little over halfway through, while its dust is brightest.

**Left to the builder:** speck size and halo, exact easing, and how the dust is drawn cheaply.

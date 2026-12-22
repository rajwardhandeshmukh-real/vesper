# Lyrics as beautiful as the flower — design

Approved by the user on 2026-12-22 ("Go ahead").

## Why

The user: "we have worked a lot on the flower and the dragon but not the lyrics, i want them as beautiful
as them". They asked for three things, plus "no mistakes":

1. When another singer sings over the main artist, show that singer's words in smaller text under the line.
2. Louder lyrics get bigger words.
3. Show how the words are sung, and add more to make the lyrics more beautiful.

## What we know (constraints)

- Lyrics come from LRCLIB (synced LRC, sometimes the `lyricsfile` with word timing). Neither says who
  sings. Lyric writers mark a second voice with round brackets: `main words (echo)`, `(Oh) here we go`,
  or a whole line in brackets. One real song had 24 such lines out of 140. Today Vesper shows them
  inline at full size.
- Vesper can't hear the music: the user chose no audio recording. So loudness has to be guessed from
  the words. It will usually be right, but it is a guess, not a measurement.
- A duet where singers take turns without brackets can't be told apart. Square-bracket labels
  ("[Chorus]") are left as they are.
- Look rules the user has given before still hold:
  - Lyrics show one line at a time, never a scrolling list.
  - A said line fades out as the next slides in. They loved this.
  - Letters glow as they are sung.
  - Nothing jumps to the beat. Motion is smooth.
  - Things fade fully and never vanish halfway.
  - Serif font with a matte grain.
- Never put real lyrics in the repo, tests or screenshots. Previews use made-up words.

## Approaches considered

- **Chosen: work it out once, draw it every frame.** When lyrics arrive, a pure function turns the
  timed lines into the lines to show. It moves bracketed words into a second-voice list, folds
  whole-bracket lines into the line they answer, and gives every word a loudness. The views draw from
  that. It can be tested without real lyrics and costs nothing per frame.
- Work it out per frame in the views. This was rejected: wasted work every frame, and hard to test.
- Ask lyric services for real singer and loudness data. This was rejected: LRCLIB has none, Apple's own
  lyric timing isn't available to other apps, and listening to the audio was ruled out by the user.

## Design

### Second voice

- A word inside `( )` belongs to the second voice. The brackets are dropped from what's shown.
  - A word that mixes both, like `baby(yeah)`, is split, and its time is shared by letters.
  - A `)` with no `(` before it means the line started in brackets. A `(` left open runs to the end of
    the line.
- A line that's all in brackets joins the line before it as that line's second voice, when it starts
  within 3 s of that line being sung. Otherwise it stands alone, drawn at second-voice size.
- A line stamped within 0.3 s of the one before it, sung over it, also becomes that line's second voice.
- The second voice is drawn as a smaller line, in italics, under the main line:
  - about 0.56 of the main size
  - glowing in the album's second colour
  - lit word by word as it's sung
- Words that come in on a later line slide in under the main line when they're about to be sung. The
  main line stays up until they've been sung.

### Louder means bigger

- Each word gets a loudness from 1 to 1.32, which multiplies its font size. Text is laid out at that
  size, so nothing overlaps.
  - **Chorus:** a line that comes round again (the same rule as `Rhythm.chorusLines`) gets +0.12.
  - **Shouted:** a word in capitals of 2 or more letters gets +0.18, unless most of the song is in
    capitals. A word ending in `!` gets +0.12, and a whole line ending in `!` gets +0.06.
  - **Stretched spelling:** a letter three or more times in a row (`sooo`, `yeahhh`) gets +0.15 and
    counts as held.
  - **Held:** a word sung for 0.6 s or more gets up to +0.2, reaching it at 1.8 s.
- The second voice is the "quiet aside": smaller by design.

### How words are sung

- **Light fills each word:** a soft-edged wipe runs left to right over exactly the time the word is held,
  instead of whole letters popping. Unsung letters stay dim, as today.
- **Held notes:** while a held word sounds, it swells by up to 5% and its letters spread slightly apart
  (0.015 em a letter, at most 0.05 em at the edges), so the spaces round it stay clear. Then it settles.
  The first stills used 7% and 0.14 em, which nearly closed the space before the word.
- **Quick words** (rap) snap in with a small swell of 4% that settles at once.
- **Glow:** sung words glow in the album's liveliest colour, or rose when the album has no real colour.
  The glow is drawn in its own layer over the letters, so their dark shadow can't dim it. It's its own
  pass too: two shadows stacked on the grain-filled letters drew no glow at all, which the old lyrics
  also did.
  The glow brightens a little on each beat, using the same beat pulse as the interlude dots. Nothing
  moves on the beat.
- **Lines arriving:** letters rise into place one after another, about 0.3 s across the line, fading and
  sharpening as they come.
- **Lines leaving:** a said line's letters drift down and fade like the falling petals. They go in the
  order they were sung, each with a slight sway and turn, and fade fully before they go.
- The interlude dots glow in the same colour as sung letters.

### Riding a dragon

- The ring of lyrics round the flower gets the same loudness sizes, the same wipe, glow colours and
  held swell.
- The second voice runs on a smaller ring just inside, on the flower side, in italics at second-voice
  size.
- Lines keep sliding round the oval as they do today.

## Where it goes

- New `Bloom/Sources/BloomCore/Voices.swift`: the bracket split, the merging and the loudness. Pure
  functions, tested.
- `LyricLine` gains `backing: [LyricWord]` and `LyricWord` gains `loud: Double?`. Both decode from
  older saved songs. They're filled in only on the lines prepared for showing. `model.lyrics` stays as
  fetched (it's what gets saved, and what the beat is lined up from). The model keeps the prepared
  lines separately, and the lyrics views and the dots use them.
- `LyricStage` counts the second voice in when a line has been said, and keeps a line up until its
  letters have fallen.
- `Views.swift`: `LyricLineView` and `SungTextRenderer` are rebuilt. `LyricRing` gets the sizes, the
  wipe and the inner ring.
- `BloomPreview --lyrics outDir` renders stills from made-up lines: a crossfade, a held note, a
  shout, a chorus and a second voice.
- `docs/design.md` describes the new lyrics.

## Left to the builder

- Exact timings and distances, within the numbers above, tuned from rendered stills.
- How the soft wipe is drawn (a gradient mask on the letter being lit).

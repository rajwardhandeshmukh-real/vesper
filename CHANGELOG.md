# Changelog

All notable changes to Vesper. Versions follow [semantic versioning](https://semver.org).

## 1.3.1 — 2026-12-23

The flower glows more, all the time and on every beat.

- **A stronger glow.** The soft light round the flower is about one and a half to two times as strong between
  beats, and it swells further on each beat.
- **Just as soft on a big screen.** The glow used to shrink to a thin outline on a full Retina screen. It now
  keeps its width in every window and on every display.

## 1.3.0 — 2026-12-23

As the flower lets go, the bud beside it opens. And more glow, better dragons, and a way back from a zoom.

![A bud opening into a small flower, in five steps](https://raw.githubusercontent.com/rajwardhandeshmukh-real/vesper/main/docs/screenshots/opening.jpg)

- **The bud opens through the song.** It loosens as the first petal falls and unfolds a little at a time. By
  the time the last petal is on its way down and the dragons breathe fire, a small fresh flower of the same
  kind is glowing beside the bare stem. Go back in the song and it closes again.
- **More glow.** The flower and the dragons shine clearly brighter, with a wider, softer halo. Dark and blue
  albums make a glowing flower too.
- **Better flowers.** Fine veins run out to brighter rims, the front petals stand out from the ones behind, and
  the stray streaks between them are gone, so a full rose shows every layer.
- **Better dragons.** Emerald scales, a belly that burns like a furnace, a crest of blades along the back,
  heavier horns, slit eyes, a full tail fin, and legs that paddle. On each bar a light runs down the body from
  head to tail.
- **A Recenter button.** Zoom in, or ride a dragon, and it appears at the bottom right: one click glides back to
  the normal view. (Double-click and ⌘0 still work.)
- **Fixed: jitter on the dragons.** Their spikes and legs no longer twitch where the body climbs, their words
  stay put on the skin instead of sliding and flickering, and a late frame no longer shows as a judder.
- **Fixed: lyrics over the title while riding a dragon.** In full screen on a Mac with a notch, the title moves
  down but the lyrics that circle the flower did not, so they ran into the artist's name. They now stay below
  it in every window, even at their loudest and biggest.

## 1.2.0 — 2026-12-22

Fuller stems, and a little more light on every beat.

![A rose, a camellia, a lotus and a dahlia, each with a closed bud beside it](https://raw.githubusercontent.com/rajwardhandeshmukh-real/vesper/main/docs/screenshots/buds.jpg)

- **New stems.** Each one is slim under the bloom, stout at the ground and sways in a long curve. The
  leaves are bigger, with veins and clean rows of words right up to their edges, and they grow on real
  stalks. Every flower also carries a closed bud in its own colour, waiting beside the bloom.
- **Brighter beats.** Everything glows a little more on each beat, and the soft ones can be seen too.

## 1.1.2 — 2026-12-22

Pause whenever you like: the lyrics settle.

- **Fixed: lines left half faded in a pause.** Pausing as one line went and the next came in froze both on
  top of each other. The fade now finishes, the line you're on stays, and its light waits where the singer
  stopped. Playing again carries on from there without a jump.

## 1.1.1 — 2026-12-22

Lyrics on time, and in every language; and every flower stands on a stem of its own.

![A rose, a lily, a lotus and a cosmos on their new stems](https://raw.githubusercontent.com/rajwardhandeshmukh-real/vesper/main/docs/screenshots/stems.jpg)

- **Fixed: lyrics that came late.** Many songs have two timings: one tapped in by a person, one worked out
  by a program. Vesper always took the program's, which could be seconds late. It now compares every
  timing of a song and takes the one that people agree on and that keeps time through the repeats.
- **Fixed: missing openings.** A word or line sung before the first verse is no longer left out.
- **Songs in other languages.** Japanese, Chinese and Thai lines light up word by word instead of all at
  once. Arabic, Urdu and Hebrew are read, lit and set from the right, and Arabic and Hindi letters stay
  joined, also in the ring round the flower. A second singer marked with wide brackets （ ） is found.
- **Fixed: no lyrics after skipping quickly.** The lyrics service only answers so many questions at once;
  Vesper now asks again when told to wait, instead of giving up on the song.
- **More songs found:** when the singer's name is written another way ("비비" and "BIBI"), when several
  artists are named together, and when the title or album has a plus sign in it.
- **Only what is sung is shown:** no songwriter credits, "[Chorus]" labels or translations between the lines.
- **Words keep better time** in songs where only the lines are timed: they follow each song's own pace.
- **New stems.** The stem now bends into the bloom instead of standing straight under it, is thicker and
  brighter, and each kind of flower has its own: a rose has thorns and toothed leaves, a lily slim blades
  all the way up, a lotus round pads, a cosmos leaves as fine as threads. All of it is still written in
  the song's title.

## 1.1.0 — 2026-12-22

The lyrics are drawn anew, and the glow now lands on the beat.

![Two singers in Vesper's lyrics](https://raw.githubusercontent.com/rajwardhandeshmukh-real/vesper/main/docs/screenshots/lyrics.jpg)

- **A second singer.** When someone sings over or answers the main singer, their words appear smaller
  and in italics under the line, glowing in a colour of their own. This works when a song's lyrics mark
  those words with brackets; duets without them still show as one voice.
- **Louder words are bigger.** Choruses, words in capitals, exclamations, stretched spellings and long
  held notes are drawn larger. Vesper never listens to the song, so it works this out from the words
  and their timing.
- **Words light up as they are sung.** The light fills each letter from left to right: a held note fills
  slowly and swells a little, a quick word snaps in.
- **Lines rise in and melt away.** Letters rise into place one after another; once sung, they drift up,
  flare in the album's colour and melt into light.
- **Riding a dragon,** the ring of lyrics round the flower has all of this too, with the second singer on
  an oval just inside the first.
- **The glow lands on the beat.** Vesper finds the true beat of songs whose tempo it used to misread, and
  each glow is at its brightest on the beat itself rather than just after it.
- **One big burst of light,** in the last second of the song, instead of several guessed moments along
  the way. The fire at the end is unchanged.
- **Fixed:** glow effects that relied on graphics maths with no defined result.

## 1.0.0 — 2026-12-22

The first public release of Vesper, a Mac app that turns whatever Apple Music is playing into a
living picture.

![Vesper playing a song](https://raw.githubusercontent.com/rajwardhandeshmukh-real/vesper/main/docs/screenshots/playing.jpg)

- **A flower for every song.** A 3D flower grown from the song's title, made entirely of the title's
  small words in glowing rows with hollow gaps between them. It rises from particles when Vesper
  opens, turns slowly, and drops its petals one by one through the song, the last as the song ends.
- **Three dragons**, made of the same words, circle the whole flower without ever passing through
  it, and breathe fire as the song ends. Click one to ride along and see what it sees.
- **Lyrics** line by line in a serif, each letter glowing as it is sung. Sung lines fade out and the
  next slides in. In quiet parts of a song, three dots light up one by one until the words start.
- **Careful timing.** Vesper compares every upload of a song's lyrics on LRCLIB and uses the timing
  the careful ones agree on, so lines are not late and openings are not missed.
- **The album's two main colours** make a vivid moving gradient that pulses on the beat. The beat is
  worked out without recording any sound.
- **Controls** for Music always on screen, zoom anywhere with a pinch or scroll, Vesper's own edge to
  edge full screen that hides the pointer and menu bar after 5 seconds, and the Mac kept awake while a
  song plays.
- **An optional screen saver** that shows the same picture.
- Runs on Apple silicon and Intel Macs with macOS 15 or later.

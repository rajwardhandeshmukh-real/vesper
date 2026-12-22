# Changelog

All notable changes to Vesper. Versions follow [semantic versioning](https://semver.org).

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

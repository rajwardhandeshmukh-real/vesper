# Vesper

**A flower for every song.** Vesper is a native Mac app that follows whatever Apple Music is playing
and turns it into a living picture: a 3D flower grown from the song's title, circled by three green
dragons, beside the lyrics lighting up as they are sung, over a moving gradient of the album's colours.

![Vesper playing a song](docs/screenshots/playing.jpg)

## What it does

- **A flower for every song.** Its shape comes from the title, and every part of it, like the dragons,
  is made of the title's words in glowing rows with hollow gaps between them. It forms from rising
  particles when the app starts and spins slowly; its petals fall through the song and the last one
  lands as the song ends.
- **Three dragons** circle the whole flower, never through it, and breathe fire as a song ends.
  Click one to ride along and see what it sees.
- **Lyrics** line by line in a serif, each letter glowing as it is sung. In quiet parts of a song
  three dots stand in their place and light up one by one until the words start.
- **The album's two main colours** make a vivid moving gradient that pulses on the beat. The beat is
  worked out without recording any sound: the tempo comes from Apple's public 30-second preview clip
  and is lined up with the synced lyrics.
- **Controls** for Music are always on screen; pinch or scroll to zoom anywhere; full screen hides
  the pointer and menu bar after 5 seconds. While a song plays, the Mac does not sleep or lock.

| Launch | Quiet part of a song | Riding a dragon |
|---|---|---|
| ![Launch splash](docs/screenshots/splash.jpg) | ![Three dots](docs/screenshots/dots.jpg) | ![Dragon's view](docs/screenshots/riding.jpg) |

## Build and run

Needs macOS 15 or later on Apple silicon, the Music app, and the Swift command-line tools
(`xcode-select --install`); Xcode is not needed.

```bash
cd Bloom
./build.sh                 # builds Bloom/build/Vesper.app (and an optional screen saver)
open build/Vesper.app
```

The first time, macOS asks to let Vesper control Music. Run the tests with `./scripts/test.sh`.

Lyrics come from [LRCLIB](https://lrclib.net) and artwork from Apple's iTunes Search API; Vesper
compares every LRCLIB upload of a song and uses the timing the careful ones agree on.

## Layout

- `Bloom/Sources/BloomCore`: the scene (flower, dragons, fire, camera), the lyrics, beats and colours
- `Bloom/Sources/BloomApp`: the app: following Music, fetching lyrics and artwork, the window
- `Bloom/Sources/BloomSaver`: the optional screen saver
- `Bloom/Sources/BloomPreview`: renders stills, video and checks (`--ui`, `--stills`, `--fire`, `--fireswap`)
- `docs/design.md`: the design and the decisions behind it

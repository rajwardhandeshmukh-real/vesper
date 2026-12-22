# Vesper

**A flower for every song.** Vesper is a native Mac app that follows whatever Apple Music is playing
and turns it into a living picture: a 3D flower grown from the song's title, circled by three green
dragons, beside the lyrics lighting up as they are sung, over a moving gradient of the album's colours.

**[⬇ Download Vesper for Mac](https://github.com/rajwardhandeshmukh-real/vesper/releases/latest/download/Vesper.dmg)**
(free, macOS 15 or later, Apple silicon or Intel) · [Website](https://rajwardhandeshmukh-real.github.io/vesper/)

![Vesper playing a song](docs/screenshots/playing.jpg)

## What it does

- **A flower for every song.** Its shape comes from the title, and every part of it, like the dragons,
  is made of the title's words in glowing rows with hollow gaps between them. It forms from rising
  particles when the app starts and spins slowly; its petals fall through the song and the last one
  lands as the song ends. The bud beside it opens as they fall, so a small fresh flower is left.
- **Three dragons** circle the whole flower, never through it, and breathe fire as a song ends.
  Click one to ride along and see what it sees.
- **Lyrics** line by line in a serif, each letter filling with light as it is sung, then drifting up and
  melting away. Louder words are bigger, and a second singer's words glow in their own colour under the
  line. In quiet parts of a song three dots stand in their place and light up one by one until the
  words start.
- **The album's two main colours** make a vivid moving gradient that pulses on the beat. The beat is
  worked out without recording any sound: the tempo comes from Apple's public 30-second preview clip
  and is lined up with the synced lyrics.
- **Controls** for Music are always on screen; pinch or scroll to zoom anywhere, and a Recenter
  button brings you back; full screen hides the pointer and menu bar after 5 seconds. While a song plays, the Mac does not sleep or lock.

| Launch | Two singers | Quiet part of a song | Riding a dragon |
|---|---|---|---|
| ![Launch splash](docs/screenshots/splash.jpg) | ![A second singer under the line](docs/screenshots/lyrics.jpg) | ![Three dots](docs/screenshots/dots.jpg) | ![Dragon's view](docs/screenshots/riding.jpg) |

## Install

1. Download **[Vesper.dmg](https://github.com/rajwardhandeshmukh-real/vesper/releases/latest/download/Vesper.dmg)**
   (always the newest version; every release is on the [releases page](https://github.com/rajwardhandeshmukh-real/vesper/releases))
   and open it.
2. Drag **Vesper** onto **Applications**.
3. Open Vesper. The first time, macOS says it could not check Vesper for malware. That is because
   Vesper is a free app that is not notarized by Apple (notarizing needs a paid Apple developer
   account). Click **Done**, open **System Settings › Privacy & Security**, scroll down to
   *"Vesper" was blocked*, click **Open Anyway** and confirm. You only do this once.
4. When Vesper asks to control **Music**, click **OK**, then play a song in Music.
   (To change it later: System Settings › Privacy & Security › Automation › Vesper.)

**Screen saver (optional):** double-click **Vesper.saver** in the disk image, then choose Vesper in
System Settings › Screen Saver. If macOS blocks it, use **Open Anyway** as in step 3.

Each release also has plain zips of the app and the screen saver, and `SHA256SUMS.txt` to check a
download with `shasum -a 256 -c SHA256SUMS.txt`.

**Needs** macOS 15 or later on an Apple silicon or Intel Mac, the Music app (an Apple Music
subscription or your own library), and the internet for lyrics and album art.

## Using it

Vesper follows Music on its own: play, skip or seek in Music, or with Vesper's buttons, and it keeps up.

| Keys | Does |
|---|---|
| Space | Play or pause |
| ⌘→ / ⌘← | Next / previous song |
| ⌃⌘F | Full screen (Esc to leave) |
| ⌘= / ⌘- / ⌘0 | Zoom in / out / back to the normal view (or pinch, or scroll) |
| ⌘R | Ride a dragon (or click one; Esc to get off) |
| ⌘E | Preview the ending fire |
| ⌘D | Preview the final burst |

## Privacy

Vesper has no accounts, ads, analytics or tracking. To find a song's lyrics, artwork and tempo it
sends only the song's title, artist, album and length to [LRCLIB](https://lrclib.net) and to Apple's
iTunes Search API (with your Mac's region, so Apple looks in the right store), and downloads the
song's public 30-second preview from Apple. It never records
sound. What it keeps is in `~/Library/Application Support/Inkbloom`.

## Uninstall

Drag Vesper from Applications to the Trash, and delete `~/Library/Application Support/Inkbloom`.
For the screen saver, delete `~/Library/Screen Savers/Vesper.saver`.

## Build from source

Needs macOS 15 or later, the Music app, and the Swift command-line tools (`xcode-select --install`);
Xcode is not needed.

```bash
cd Bloom
./build.sh                 # builds Bloom/build/Vesper.app for this Mac (and installs the screen saver)
open build/Vesper.app
```

Run the tests with `./scripts/test.sh`. `./scripts/release.sh` builds the downloads (one app for
Apple silicon and Intel, as a disk image and zips) into `Bloom/dist`; with `--publish` it also tags the
version from `Resources/App-Info.plist` and publishes a GitHub release with notes from
[CHANGELOG.md](CHANGELOG.md).

Lyrics come from [LRCLIB](https://lrclib.net) and artwork from Apple's iTunes Search API; Vesper
compares every LRCLIB upload of a song and uses the timing the careful ones agree on.

### Layout

- `Bloom/Sources/BloomCore`: the scene (flower, dragons, fire, camera), the lyrics, beats and colours
- `Bloom/Sources/BloomApp`: the app: following Music, fetching lyrics and artwork, the window
- `Bloom/Sources/BloomSaver`: the optional screen saver
- `Bloom/Sources/BloomPreview`: renders stills, video, checks and the website's 3D (`--ui`, `--stills`, `--fire`, `--fireswap`, `--webexport`)
- `site`: the website; after committing a change to it, `Bloom/scripts/publish-site.sh` publishes it
  to GitHub Pages (the `gh-pages` branch)
- `docs/design.md`: the design and the decisions behind it

## License

Vesper is free and open source under the [MIT License](LICENSE).

Vesper is not made by or affiliated with Apple. Apple Music is a trademark of Apple Inc. Vesper
includes no lyrics or album art; it fetches them while you listen, and they belong to their owners.

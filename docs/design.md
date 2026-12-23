# Vesper — design

## What and why
A personal Mac app that follows whatever Apple Music is playing and turns it into a living picture:
synced lyrics beside a 3D flower grown from the song's title, circled by three green dragons, pulsing on
the beat, over a moving gradient made from the album cover. A matching screen saver shows the same scene
when chosen in System Settings.

## Goals
- No Apple developer account, MusicKit token or Xcode. Reads the local Music app.
- New song → new flower, always the same flower for the same title.
- Everything 3D is built in code (no models or image files).
- The flower never jumps on the beat: it glows with it and spins slowly; its petals fall through the song.
- Lyrics: elegant serif, slight matte grain, stretched 10% taller, each letter lit and glowing in the
  album's colours as it is sung; louder words bigger; a second singer smaller, under the line.
- Background: slow moving mesh gradient from the album art's dominant colours.
- A screen saver version (optional; the user's own Apple screen saver stays selected).
- While a song plays and Vesper is on screen, the Mac does not sleep or lock itself.

## Non-goals / anti-goals
- Not a music player: the controls only drive Music.app (play/pause, skip, shuffle, repeat).
- No piracy. Nothing listens to the Mac's sound; the only audio fetched is Apple's own public
  30-second preview clip, measured for its tempo and deleted at once.
- Fails if it stutters or looks cheap: aim for 60 fps and soft lighting.

## Constraints
- macOS 26, Apple Silicon, Swift 6.3 command-line tools only (no Xcode).
- macOS gives third-party apps no way to draw on the real lock screen. A lock-screen mode (starting
  Vesper's screen saver over the locked Mac) was built, tested and then removed at the user's request
  (2026-12-22) in favour of simply not letting the Mac lock while a song plays.
- Music.app does not expose lyrics of streamed songs to other apps → LRCLIB (free public API; song title
  and artist are sent to lrclib.net).
- No permission beyond Automation for Music: the beat is worked out, not heard (see Beat). The song
  title and artist go to lrclib.net (lyrics) and itunes.apple.com (artwork and the preview clip).

## Approaches considered
1. **Native Swift + SceneKit + SwiftUI (picked).** Small, fast, real 3D with lighting; ScreenSaver.framework
   can reuse the same SceneKit code. Built with `swiftc`, packaged by a script.
2. Web (Three.js in a WebView). Easy shaders, but heavier and awkward inside a screen saver.
3. Raw Metal. Most control, far more code for the same picture.

## How it works (current, Vesper)
- **Music bridge:** AppleScript (`NSAppleScript`) polled twice a second plus Music's
  `com.apple.Music.playerInfo` notification → title, artist, album, duration, position, artwork.
  All AppleScript runs on its own background queue; artwork is decoded, downsized and turned into
  colours on another, so the animation never waits for Music.
- **Lyrics:** looked up the moment the song changes (before the artwork), from LRCLIB `/api/get` and
  `/api/search` together. The exact match is shown as soon as it arrives; once every upload is in,
  LyricPick takes the timing most voices agree on (at least 70% of shared lines within 0.5 s). One upload
  can hold two timings, a person's lines (`syncedLyrics`) and a program's words (`lyricsfile`): they are
  weighed apart, the program is one voice however often its file was sent in, and so are near copies of
  one upload. Between sides within a vote of each other, the one whose repeats come round evenly wins (the
  music under a repeat is the same, so every line comes the same time later), unless the other is no
  worse than careful tapping (0.2 s); then votes, then far more uploads, then the more complete side.
  With three voices a line that is out is put right, an opening most of them have is put back, and
  word times are kept where they start the line at the same moment. (1.1.0 always used the program's:
  "oh yeah?" came 1.5 s late, one line 7 s.) Uploads for another length of recording, or with junk timing (lines all at
  0:00 or crammed together), are never used. (Runaway's exact match ran 3 s late and lacked its opening;
  two independent uploads agreed to 0.2 s.) Preferred format: the `lyricsfile` field with word-level
  timing (syllable pieces joined back into words); then synced `.lrc` lines, word times estimated from
  each line's syllables at the song's own pace; then plain lyrics spread over the song; then Music's own lyrics.
  Instrumental and karaoke versions get none. Lyrics arrive about a second after the song starts.
  `LyricTidy` takes out what is not sung: credits, part names, a translation under every line, and word
  times too fast to be sung. When nothing is found: the first artist alone, then the title alone (same
  length, and the same artist or a name in another script), then the names Apple's American store has.
- **Other languages** (`Writing`): lines without spaces (Japanese, Chinese, Thai) are cut into words by
  Apple's tokenizer; letters that join (Arabic, Hindi and its neighbours) are drawn as whole words the
  light crosses; Arabic, Urdu and Hebrew run from the right, in the light, the lines and the ring. A
  song is shown in the script its title is in, or else the one most uploads use.
  `BloomPreview --languages outDir` draws made-up lines in 20 languages.
- **Lyrics view:** one line at a time, never a scrolling list. The letters of a line rise into place one
  after another just before it is sung; once it has been said each letter, in the order they were sung,
  keeps moving the way it came in: it drifts up a little, grows slightly, flares in the album's colour
  (at its own brightness, not dimmed as the letter fades) and melts into light, while the next line
  rises in. (Falling like petals came first, then glowing dust; the user chose the drift.) Letters start
  dim, and the light fills each one smoothly from left to right: a slow, held word fills letter by
  letter across the time the singer holds it, swelling a little with its letters parting slightly; a
  quick word snaps in. Sung letters glow in the album's liveliest colour (rose when the cover has none),
  a little brighter on the beat, and the glow fades just after the word ends. Font: New York (the
  system serif), slightly stretched vertically, matte grain fill. Each voice is drawn in three layers
  laid out alike: the letters' dark shadow, the glow, then the letters once (a glow drawn with the
  letter thickened it; drawn with the grain fill, shadow and glow lit every letter).
  - **A second voice** (`Voices`): lyrics services mark backing and duet parts with round brackets, so
    bracketed words (inline, or a whole bracketed line sung within 3 s of the line before or stamped
    with it) are sung under the line, smaller (0.56), in italics, glowing in the album colour furthest
    in hue from the first. The line above stays up until they are sung; each run of them rises in just
    before it is sung. Duets without brackets are not detected.
  - **Louder, bigger** (`Voices.loudness`): Vesper never hears the song, so how loud a word is sung is
    guessed from the words: chorus lines (seen twice or more), shouted words in capitals (unless the
    whole song is in capitals), "!", stretched spellings ("sooo") and long held notes are drawn bigger,
    up to 1.32 times. Guessed word timings never count as held.
  All of this is computed from the song position every frame (a custom text renderer), not SwiftUI
  animations. `BloomPreview --lyrics outDir` renders stills of it from made-up lines.
- **Colours:** artwork downsampled to 48², k-means started from colours far apart (so a small vivid
  accent, like the red tape on Yeezus, keeps its own colour), specks under 1.5% dropped → up to 5
  colours; fallback colours hashed from the album name.
  Backdrop: a vivid, moving gradient between the cover's two most dominant colours, drawn by a shader
  behind the 3D scene. The first is the cover's main colour; the second is the next one that clearly
  differs from it, and on a black, white or grey cover that is its strongest real colour if it has one
  (Yeezus: grey into the red of the tape). Colours keep their hue but are made rich (pastels turn deep
  and saturated), while staying darker than the glowing words; greys stay quiet. The two colours swirl
  round each other like slow smoke and flow faster on every beat; the light pooled behind the flower
  swells on the beat; the first beat of each bar sends a soft ripple out from the flower; the burst in
  a song's last second sends a bigger one. The swirl is tied to the way the camera faces (riding a
  dragon, the colours sweep round you like a sky), the edges fall away, and a fine one-step grain
  keeps it from banding.
- **Flower from the title:** nine species (rose, peony, lotus, dahlia, ranunculus, anemone, lily,
  camellia, cosmos), picked from the title's hash; two songs in a row never get the same species. Each
  petal is a parametric surface (outline, cup, curl, ruffle, wrap) placed by golden-angle spiral or by
  rings. The surface is covered in rows of the title's words that follow the petal's outline. Only the
  letters exist: no tiles, cards or panels behind them, so everything between and inside the letters is
  empty and the words float in the scene. Words glow (soft halo + camera bloom), some burn white, rims
  are brighter. Closed shapes (stem, dragon bodies, skulls) draw only their outside, so letters on the
  far side never show through backwards. Fine veins run out to the rim, and in an open bloom light wells up from the heart;
  the petals nearest the viewer stand out from the ones behind. Down a petal's sides, where the rows run
  together, and on petals seen edge on, the words fade instead of being squashed into bright streaks.
  Petal colours are lifted until they glow (blues most). A crowded bloom (a ranunculus is eleven petals
  deep, a rose three, a lily hardly any) gives less light per petal, most of all from its inner petals, and
  lifts about a third as much on the beat, while its outer rims shine brighter: lit all alike, petals behind
  petals add up to one solid patch and the words drown. Its inner rims are held back too, the palest most: seen
  from the side they lie one on another and ran into a white patch. A test holds every flower, in pink, green,
  blue and amber albums, to the light it gave in 1.3.0: more light in all, a third more glow round the words at
  rest, a quarter more on a full beat, a bigger jump between the two, and never as much as a quarter of it
  plain white.
- **Petals over the song:** the petals leave one at a time, evenly through the song (from a little after
  it starts), timed from Music's position and the song's length, so the last one has fallen and faded
  just as the song ends. Each drifts down at the pace that carries it from the bloom to below the flower
  in one fall (about 10 s), fluttering and turning, and fades out smoothly as it sinks past the bottom
  of the flower; nothing vanishes while still visible. Seeking back (or the song starting again) grows a
  fresh set; a new song brings a new flower. Petals passing close to the camera fade so they never fill
  the view.
- **Beat, without listening:** no audio capture and no permission. The tempo is measured from Apple's
  public 30-second preview of the song (found through the iTunes Search API by title, artist and length;
  spectral-flux onsets, autocorrelation with a preference for usual tempos, then a fine fold over the
  clip; folded into 70–160 BPM and snapped to the half-BPM grid music is usually made on). The beat,
  not its subdivisions: busy sixteenths or a riff on every third eighth make a clip most like itself
  3/4, 5/4 or 3/2 of a beat later, and a grid at that pace lands on the beat and off it by turns, so
  the glow looked random (a 142 BPM song was read as 94.6, two thirds of it). So the pace
  found is checked against those near relations (each with its double and half) by folding the low
  end alone (below 200 Hz: kick, snare body, bass, where a soft tap or hi-hat cannot outweigh a kick):
  at the real beat the kicks and snares gather on one moment, at the others they spread over two or
  three; a relation that folds a quarter more sharply takes over. Swing and 6/8 keep their beat, and
  with nothing in the low end the first pace stays. The beat
  grid is then lined up with the song through its synced lyrics: line starts and real word timings
  (held notes count most) give the phase, followed through the song window by window so it never
  drifts; lines start on the first beat of a bar, which sets the accents. No clip → the file's own
  BPM tag, or a tempo from word timings, or an even 100 BPM, played more softly. The scene plays these
  beats against the song's clock, which eases onto Music's position each poll. Each beat's kick fires
  early by as long as the glow takes to swell to its brightest (worked out frame by frame from where
  the glow is and how fast it swells), so the brightest moment is on the beat, to the nearest frame;
  it had been a fixed 40 ms, which left the glow about 30–70 ms late. A seek or pause never causes a rush of
  beats. How sure it is (how tightly line starts, then words, sit on the beats) sets how sharply the
  glow rises. The screen saver gets the same beats through the song file. A note of what was found
  goes to `rhythm.txt`.
- **Fire:** only as the song ends: 6.5 s before the end each dragon breathes fire in turn, then all three
  together (not when you skip into the last seconds). ⌘E previews it without using up the real ending.
  The next song never inherits the fire, and each breath is cleared away once its last flame has died
  (3.2 s). The fire comes from nodes the scene owns that follow each mouth, never from a dragon's own
  node: dragons are replaced on every new song, and flames left on a freed node crashed SceneKit
  (fixed 2026-12-22). The flower itself never jumps to
  the beat; it only turns slowly on its Y axis, the opposite way round to the dragons.
- **Burst:** the biggest glow (everything at its brightest, a strong band of light up the flower, a
  big ripple through the backdrop, the dragons surging) comes once, as the last second of every song
  begins, and nowhere else: not when you skip into that second, again if the song plays again. It
  used to come at "big moments" guessed from the lyrics (choruses coming in, the singing returning
  after a break, every sixteen bars without lyrics), which the user found did not suit any song.
  ⌘D previews it.
- **Dragons:** three green wyrms written in the same floating glowing words (no wings: the user found
  them goofy). The head has a squared skull, heavy angry brow ridges over narrow burning slit-pupil eyes,
  flaring cheekbones with a frill of spikes, smouldering nostrils, long swept-back gnarled horns, curved
  ivory fangs (long canines) and a mouth that glows like embers inside; the jaw is always slightly open
  in a snarl. A mane of quills runs down the neck, and a crest of raked blades along the spine, tallest
  over the shoulders, ember at the root and burning gold along the edge. The body is emerald with big
  overlapping scales, deeper along the back, and banded gold belly plates that burn like a furnace at the
  throat; its outline catches light. Heavy fore and hind legs paddle slowly and end in hooked talons; the
  tail ends in two crossed barbed blades, so it shows from every side. On the first beat of each bar a
  light runs down the body from head to tail. They spiral round the whole flower, rising past
  the bloom and falling past the leaves. The orbit radius at each height comes from measuring the flower
  itself, so no part of a dragon passes through any flower (a test checks this for several species).
  Motion is smooth by construction: that orbit radius is widened then blurred (never below what the
  flower needs) and read as a smooth curve, so turns are gentle arcs; on the burst the dragons' speed and
  reach swell and settle on a spring instead of jumping; the body's ripple advances frame by frame; the
  lunges towards the flower ease in and out over 1.5 s. Skin, blades and legs all take their bearings
  from one set of directions carried down the spine from the head (`Spine`); each part looking up at the
  sky for itself made it twitch by up to 2.4° wherever the body climbed steeply. The words are fixed to
  the skin and keep their size down to the tail (`DragonSkin`: fewer rows where it is thinner), instead of
  sliding along it and shrinking to a flicker. The scene moves on by whole screen refreshes
  (`FrameClock`), so an uneven or late frame never shows as a judder. Tests fly them through beats and
  bursts and check that nothing jerks, snaps, twitches or slides.
- **Beat glow:** everything glows (camera bloom 2.3 in five widths, a tight halo inside softer ones, swelling to 4.1 on
  the beat; the words themselves up to 2.35 times as bright). The halo's width is a share of the view's height
  (1/75): the camera counts in pixels, so the fixed width it had until 1.3.0 shrank to a thin outline on a
  full Retina screen, which looked faint. Judge the glow in pictures as high as the real screen, not in small
  ones. The dragons take 80% of the beat, so the wider halo stays the flower's. (A coloured halo painted on the
  backdrop was tried too: it only looked like a brighter backdrop.) Even the softest beat gets 42% of the
  lift, so each one can be seen. The stem and leaves take 72% of the lift: green looks far brighter than pink, and their
  words would drown. On every beat the words brighten and lift towards white, the
  dragons' eyes and nostrils flare and the camera's bloom swells; on the first beat of each bar a band
  of light also sweeps up the flower and dragons in 0.75 s. Bar downbeats hit hardest, choruses harder.
  The burst, in the last second of every song, does all of it harder and makes the dragons surge.
  The glow shaders square by hand instead of raising a number that may be negative to a power, and
  keep `smoothstep`'s edges in order: Metal leaves both undefined (in WebGL the band went NaN on
  every bar and the bloom blacked out the frame). A test checks the shader text and renders a band
  and a burst.
- **Zoom:** pinch or the mouse wheel zooms in at the pointer (down to about an eighth of the normal
  distance); drag or two-finger scroll moves around while zoomed; double-click (or a two-finger
  double-tap, ⌘0, or the Recenter button) glides back. That button is a slim glyph and one word at the
  bottom right, there only while the view is zoomed in or riding a dragon (then just above the controls),
  never in the screen saver. Zooming in on a dragon keeps it in view as it flies. Only the 3D scene
  moves: the lyrics, logo and song badge stay where they are and let the mouse through.
- **Playback controls:** always on screen at the top centre, and in the bottom right corner while riding
  a dragon (the title has the top then). Shuffle, back, play/pause, forward, repeat: slender rounded
  glyphs drawn in code, no box (only a soft shadow so they read on any background); the play button is
  ringed by the song's progress; lit toggles take the album's liveliest colour with a small dot. They
  drive Music through AppleScript (`playpause`, `back track`, `next track`, `shuffle enabled`,
  `song repeat`). Also in the Playback menu: Space, ⌘→, ⌘←. The screen saver has no controls.
- **Full screen:** Vesper's own, not macOS's (which leaves a black band beside the camera housing on
  Macs with a notch). The green button, ⌃⌘F, Fn-F and View ▸ Enter Full Screen all make the window
  cover the whole display edge to edge, with square corners: the song's moving gradient fills the
  strip beside the notch too, so it changes with every song. The logo, title, lyrics and buttons move
  down below the housing. The menu bar and Dock hide, and slide in when the pointer goes to them. After
  5 s with the pointer still, the pointer and the menu bar hide until it moves. Esc (with nothing
  zoomed or ridden) or ⌃⌘F leaves. The app is built on AppKit with its own window for this; SwiftUI
  draws everything inside it.
- **Click a dragon:** you become it. The camera swoops to it and the dragon fades away (its fire still
  streams out ahead of you at the song's end), and from there the view stays locked on the bloom, centred,
  as you circle it, rising and falling with the dragon. The camera rides on a spring and zooms so the
  bloom keeps the same size; if the dragon is too close to fit the whole bloom, the view pulls back
  along its bearing instead. While riding, the song title and artist sit at the top centre, the side
  lyrics and badge hide, and the lyrics are written round the flower on an oval that hugs the bloom's
  real outline (measured every frame) but never rises into the title, which sits lower under a notch
  (`RideTitle.bottom`, with room for the loudest word): short lines arch over the top, long ones carry on
  round the bottom, reading left to right; lines slide in round the oval from the left and leave to the right.
  As in the normal view, louder words are bigger and each letter fills with light and glows in the
  album's colour as it is sung; a second voice runs smaller, in italics, round an oval just inside the
  main one (on the flower side), rising in when it is about to be sung. Double-click, Esc, ⌘0 or
  zooming out climbs back out. ⌘R rides the next dragon.
- **Stem** (`FlowerStem.swift`): each kind of flower stands on its own. The bloom leans the way the stem
  curves, and the neck bends into it, widening into a small cup that holds the petals. Every stem is a
  tube of word rows that close up with no seam and wind slowly round it, slim under the bloom and twice as
  thick at the ground (the letters keep their shape as it widens), swaying in a long S, with a joint at each
  leaf; a blush of the petals' colour runs down from the bloom. A light from the viewer's
  upper left (the `tube` uniform) keeps it round-looking whichever way the flower has turned. Leaves are
  blades whose word rows run along the edge from stalk to tip and meet at a midrib that is itself one line
  of the title, so the outline is always a clean line of words; teeth only stretch the letters of that outermost line.
  Veins of brighter words run out from the midrib, and one half catches more light. They follow each other round by the golden
  angle (pairs stand crosswise) and are rolled about the midrib and curl further towards the tip, because the whole flower turns
  once a minute and a flat leaf seen from its edge is only a line. Rose: five toothed leaflets and hooked
  thorns. Peony: long fingers in threes. Lotus: round pads on stalks of their own. Dahlia: facing pairs.
  Ranunculus: cut like parsley. Anemone: a ruff under the bloom. Lily: slim blades up the whole stem.
  Camellia: glossy ovals. Cosmos: threads, each a single line of the title. The sepals
  differ too (a lily has none). The ring of lyrics is measured from the bloom alone, the dragons' path from
  everything. Each also carries one bud.
- **The bud** (`LittleBloom.swift`) grows on a shoot of its own, on the side of the stem where it will have the
  most room once open (clear of the leaves, and of the big petals however they turn). It opens through the
  song, from the first petal's fall until halfway through the last one's (`BloomScene.budOpening`), into a
  small flower of the same kind, about a third of the big one's size: one flower a song, and this is what is
  left of it. Its petals are the big one's, scaled down (an even pick where there are many). Shut, they are
  wrapped along the bud's outline; as it opens, each one's bend, width, cup and length go over to its open
  shape, the outermost first, while the sepals fold back and the shoot nods over. The mesh is made afresh at
  each step (under 2 ms), so letters are never stretched. The dragons' room is measured with the bud at every
  stage. An unseen copy of its petals (`veil`) hides the stem and leaves behind it, which are drawn last;
  dragons and big petals still show through. Left alone at the end it keeps a small glow between beats.
  Pictures: `BloomPreview --bud outDir ["Title"] [kind …]`.
- Stem pictures: `BloomPreview --stem outDir ["Title"] [kind …]`.
- **Launch:** the app opens on a splash: the note-bloom mark and VESPER ("A FLOWER FOR EVERY SONG") in
  the middle of a pane of frosted, fluted glass tinted by soft drifting pools of the album's colours.
  After 2.6 s the glass melts away (fades, blurs and swells slightly over 1.3 s) while the scene holds
  its first flower back until then (`BloomScene.holdIntro` / `beginIntro`; a newer build waiting to go
  in keeps the dragons of the one it replaces). Then the first flower assembles from glowing title
  letters that rise from the bottom of the screen and land on it, the flower appearing from the stem
  upward as they arrive, and the three dragons fly in from random screen edges and corners and fall
  into orbit. The splash is the only place the name and logo appear in the app.
- **Now playing:** top left, the album cover at 112 pt (rounded, with a glow in the album's accent
  colour), the title in a 32 pt serif italic (up to two lines) and the artist in spaced small caps.
  The text stops short of the playback controls. With nothing playing: "Play a song in Music to begin".
- **Interludes:** while nobody sings (an intro, a break of 5 s or more, the outro, or a song with no
  lyrics found), three dots stand in the lyrics' place, in the lyrics' own look: matte paper, dim like
  a letter not yet sung. They light one after another, slowly, across the whole quiet, with the same
  glow as a sung letter (in the album's colour), so the third is fully lit just before the first line
  slides in. While
  dim they breathe; once lit they swell a little on the beat; they leave the way a sung line does,
  rising as they fade. With no words to come (the outro, or a song with no words) they stay dim
  until the song ends. (The user disliked
  the earlier small blossom, 2026-12-22.) Everything follows the song's position, so seeking and
  pausing just work. Lines of only symbols ("♪") count as quiet. Not shown while riding a dragon.
- **Smoothness:** the scene is advanced on SceneKit's render thread at the display's rate (60 Hz on the
  built-in MacBook Air screen, so 60 fps is the ceiling there; a 120 Hz screen gets 120). Each frame's
  update takes under 1 ms. The motion is stepped by a smoothed frame clock rather than the raw gaps
  between callbacks, so timing wobble never shows as judder. New flowers are built on a background
  queue and swapped in. Fading anything (petals, the old flower, the ridden dragon) goes through a
  `fade` value in the glow shaders, since node opacity has no effect on them.
- **Name and logo:** Vesper (an evening song), picked by the user over Coda, Nocturne and Refrain. The
  mark is a "note bloom": an eighth note whose head has opened into a rose seen from above (scalloped
  petals and a swirl at the heart), whose stem is the flower's stem and whose flag is a leaf with a
  midrib and veins, all drawn in rows of small glowing tiles like the app's flowers. Wordmark: VESPER in
  a light, widely spaced serif, white warming to blush. Shown only on the launch splash. The app icon is the same mark on a night-coloured tile, drawn by the app's own
  code. The bundle id stays `app.inkbloom` (and the state folder stays `Inkbloom`) so the Music
  permission already granted keeps working.
- **Staying awake:** while a song plays and Vesper's window is on screen (not minimised, hidden or
  covered), the app holds a PreventUserIdleDisplaySleep assertion ("Vesper is playing a song"), so the
  display neither sleeps nor starts the screen saver, and the Mac never locks itself mid-song. Pausing
  or covering Vesper releases it, and so does Music not answering (a question to it unanswered for
  5 s, three errors in a row, or no permission). Locking by hand and closing the lid still work as
  usual (KeepAwake.swift).
- **Screen saver:** optional; choose Vesper in System Settings ▸ Screen Saver (or through System
  Events: `set current screen saver to screen saver "Vesper"`; the old `defaults … moduleDict` is
  ignored since macOS 14). The saver trusts the app's live state for 20 s. Since macOS 14 the host process
  (legacyScreenSaver) keeps a screen saver drawing after it ends and makes a new one each time, so on
  `com.apple.screensaver.willstop` Vesper's saver takes its scene out of the window at once and, when
  it is the real screen saver (not the Settings preview), ends the host 3 s later; macOS starts it
  afresh next time. The host's sandbox may read the whole disk, so it reads the app's state folder.
  `Vesper.saver` with the same scene, reading the state the app writes to
  `~/Library/Application Support/Inkbloom`. If the app isn't running, it shows the last song's flower.
- **Releases:** free and open source under the MIT License, downloaded from GitHub Releases
  (rajwardhandeshmukh-real/vesper). `Bloom/scripts/release.sh` builds one universal app and saver
  (arm64 and x86_64, compiled twice with the command-line tools and joined with `lipo`), signed ad hoc,
  as `Vesper-X.dmg` (the app, an Applications link, the saver and "Read Me First.txt"), plain zips and
  `SHA256SUMS.txt`; `--publish` tags `vX` and publishes with the notes from CHANGELOG.md. The version
  lives in both Info.plists. There is no Apple developer account, so the app is not notarized:
  downloaders allow it once with Open Anyway in Privacy & Security (Control-click › Open no longer
  works since macOS 15). Requests to LRCLIB say `Vesper/<version> (<repo URL>)`, as LRCLIB asks.
  Each release also carries the disk image as plain `Vesper.dmg`, so
  `releases/latest/download/Vesper.dmg` is always the newest version.
- **Website:** `site/`, served by GitHub Pages (rajwardhandeshmukh-real.github.io/vesper) from the
  `gh-pages` branch, which holds exactly the committed `site/` folder: `Bloom/scripts/publish-site.sh`
  adds a commit there. (Not an Actions workflow: the GitHub CLI's sign-in has no `workflow` scope, so
  it can't push workflow files.) It is a scroll story in seven scenes drawn live in three.js
  (vendored, 0.188): grow, a dive into the petals' words, the dragons, the lyric, the ride, the ending
  (petals fall one by one as the bud opens, then fire, then the burst on the last second) and the regrowth with the
  download and install steps. The 3D is the app's own: `BloomPreview --webexport site/scene "Vesper"`
  writes the flower and dragons for "Vesper" (nodes, meshes, materials, word textures, the bud in nine
  steps of opening, the dragons' paths and clearance), and `site/js/vesper3d.js` ports the glow shader,
  backdrop, dragon skin and swim, ride camera, bud, petal fall and fire. The page's bloom pass is
  stronger than SceneKit's and weighs green above pink, so each part has its own share of the app's light there
  (`SHARE`, `LIFT`, `HALO`) and the brightest words level off. Its halo is weighted to hug the petals as the app's
  does, and is capped (`HALO.most`) so that it swells round the flower without filling the gaps between the
  words; only the burst lifts the cap a little. The beat is steady at 84 bpm and
  the lyrics are made up; `story.js` draws them as the app does (`LyricLook`): letters rise in, words
  fill with light, loud words are bigger and held ones swell, a second voice sings smaller underneath,
  and a said line drifts up, flares once in the album's colour and melts into light as the next rises
  in. Phones get a closer camera and fewer tube sides; reduced motion gets a still
  view per scene (no beat, fire or fall); without WebGL2 it is an ordinary page with pictures
  (`BloomPreview --ui dir "Vesper"`). The Download button links to
  `releases/latest/download/Vesper.dmg`; site.js fills in the newest version and size from the GitHub
  API, and without it the page still works. System serif only (New York in Safari), no web fonts or
  trackers. Add `?debug` to the address for `window.vesper` (stepping frames by hand).

## Left to the builder
Exact sizes, lighting, animation curves, layout proportions, file names.

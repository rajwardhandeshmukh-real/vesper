# Vesper's 3D scroll website: design

Approved by Rajwardhan on 2026-12-22 ("Build it").

## Intent
Replace the plain landing page with one 3D scene that moves as you scroll and tells only what makes
Vesper special. It should feel like the app itself, not like a product page.

## Goals
- The app's real flower and dragons (grown from the word "Vesper"), exported from the app and drawn
  live in the browser, so it looks like the app and keeps moving when you stop scrolling.
- Seven scenes, one per scroll: (1) words rise and the flower grows; (2) the camera dives into a petal,
  which is the title written small; (3) three dragons sweep in and circle, one brushing past the camera;
  (4) a lyric line lights up letter by letter, the background pulsing to a beat in album colours;
  (5) the ride view from a dragon's back; (6) the song ends: petals fall one by one, dragons breathe
  fire; (7) the flower regrows, then Download for Mac and three short install steps.
- A Download button always in view. Drag the flower to spin it.

## Non-goals
Controls, full screen, staying awake, the screen saver: left out as "normal". No trackers, no web fonts.

## Approaches
- **Live 3D in the browser (chosen):** three.js, the app's meshes exported by BloomPreview, the glow and
  backdrop shaders ported to GLSL, the dragons' swim ported line by line. Alive at every scroll position,
  touchable. Cost: a port to keep faithful; a few MB to load.
- Scroll-scrubbed film (Apple style): exact look, but freezes when scrolling stops and can't be touched;
  15–25 MB of frames.

## Constraints
Works on phones (lighter detail). Reduced motion: still views per scene, no continuous movement.
No WebGL: still pictures. The page must read fine before the 3D loads.

## Left to the builder
Camera paths, copy, timing, and how the scenes blend.

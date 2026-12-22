// The story: Vesper's live scene (vesper3d.js), moved by scrolling. Seven scenes, each with its own
// camera shot and its own moment: the flower growing, the close-up of its words, the dragons, a lyric
// sung on the beat, the ride, the song's end and the new flower. What you see depends only on where
// you've scrolled, except what plays out in time once it's begun (a petal falling, a breath of fire),
// so scrolling back up restores every scene.

import * as THREE from '../vendor/three-r188/build/three.module.js';
import { createVesper, clamp, smoothstep, mix } from './vesper3d.js?v=5';

const V3 = THREE.Vector3;
const root = document.documentElement;
const canvas = document.querySelector('.stage');
root.classList.add('starting');          // tells site.js that this browser could run the story at all
const ease = (x) => { x = clamp(x, 0, 1); return x * x * x * (x * (x * 6 - 15) + 10); };

// Reduced motion: a still view for each scene, nothing moving on its own.
const motionQuery = matchMedia('(prefers-reduced-motion: reduce)');
let still = motionQuery.matches;
const mobile = matchMedia('(pointer: coarse)').matches && Math.min(screen.width, screen.height) < 900;
const iOS = /iPhone|iPad|iPod/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
// The words below the flower (phones, tall windows) rather than beside it. The same query as style.css.
const tallQuery = matchMedia('(max-aspect-ratio: 11/10)');

function supported() {
  try {
    const gl = document.createElement('canvas').getContext('webgl2');
    gl?.getExtension('WEBGL_lose_context')?.loseContext();
    return !!gl;
  } catch { return false; }
}

// ---------------------------------------------------------------------------------------------
// Where you are: scene i, p through its held part (0…1), b through the hand-over to scene i+1.

const sections = [...document.querySelectorAll('[data-scene]')];
const SCENE = Object.fromEntries(sections.map((s, i) => [s.dataset.scene, i]));
const parts = sections.map((el) => ({ el, pin: el.querySelector('.pin'), copy: el.querySelector('.copy') }));
const barEl = document.querySelector('.bar');
const scrimEl = document.querySelector('.scrim');
let layout = [], pinH = innerHeight, tall = tallQuery.matches, laidOut = 0;
/**
 * Fits the words to the screen, whatever its size and the reader's text size, and finds the room they
 * leave for the flower. Words taller than their part of the screen get a window of their own there and
 * move up through it as you scroll (`slide`), so none are ever hidden behind the bar or on the flower.
 */
function measure() {
  if (root.classList.contains('still')) return;
  tall = tallQuery.matches;
  const bar = barEl.offsetHeight;
  pinH = parts[0].pin.offsetHeight || innerHeight;
  const found = parts.map(({ el, pin, copy }, i) => {
    if (!pin) return { over: 0, top: bar, bottom: parseFloat(getComputedStyle(el).paddingTop) || pinH / 2 };
    const low = parseFloat(getComputedStyle(pin).paddingBottom) || 0;
    const words = copy.offsetHeight, most = pinH - bar - low - 6;
    // The first scene's button must never wait below: its words may take all the room there is.
    const room = tall && i > 0 ? Math.min(Math.max(pinH * 0.56, 250), most) : most;
    const over = words > room + 2 ? words - room : 0;
    return { over, low, room, top: bar, bottom: pinH - low - Math.min(words, room) };
  });
  parts.forEach(({ el, pin }, i) => {
    if (!pin) return;
    const { over, low, room } = found[i];
    pin.classList.toggle('long', over > 0);
    pin.style.setProperty('--window', `${Math.round(room + low)}px`);
    // Enough scrolling to read it all, with a pause before it starts to move and after it stops.
    el.style.minHeight = over > 0 ? `${Math.ceil(pinH * 1.7 + over)}px` : '';
  });
  layout = sections.map((el, i) => {
    const r = el.getBoundingClientRect();
    return { ...found[i], start: r.top + scrollY, height: r.height };
  });
  laidOut++;
}
/** Moves words that don't fit through their window, and lets words that are leaving fade before they
    reach the flower above them. */
function slide(y) {
  parts.forEach(({ pin, copy }, i) => {
    if (!pin) return;
    const s = layout[i], hold = s.height - pinH;
    if (y < s.start - pinH * 1.2 || y > s.start + s.height + pinH * 0.2) return;
    let move = 0;
    if (s.over > 0) {
      const wait = Math.max(hold - s.over, 0) / 2;
      move = s.over * (1 - clamp((y - s.start - wait) / s.over, 0, 1));
    }
    const leaving = tall ? clamp((y - s.start - hold) / (pinH * 0.3), 0, 1) : 0;
    const look = `${move.toFixed(1)}|${leaving.toFixed(3)}`;
    if (copy.dataset.look === look) return;
    copy.dataset.look = look;
    copy.style.transform = move ? `translateY(${move.toFixed(1)}px)` : '';
    copy.style.opacity = leaving ? (1 - leaving).toFixed(3) : '';
  });
}
function where(y) {
  const n = layout.length;
  for (let i = 0; i < n; i++) {
    const s = layout[i];
    if (i === n - 1) return { i, p: clamp((y - s.start) / Math.max(s.height - pinH, 1), 0, 1), b: 0 };
    if (y < s.start + s.height) {
      const hold = Math.max(s.height - pinH, 1);
      if (y < s.start + hold) return { i, p: clamp((y - s.start) / hold, 0, 1), b: 0 };
      return { i, p: 1, b: clamp((y - s.start - hold) / pinH, 0, 1) };
    }
  }
  return { i: 0, p: 0, b: 0 };
}

// ---------------------------------------------------------------------------------------------
// The album colours: the backdrop is two colours of the cover, made rich but kept dark
// (BloomScene.backdropColors), in linear light.

function hsb(hex) {
  const r = ((hex >> 16) & 255) / 255, g = ((hex >> 8) & 255) / 255, b = (hex & 255) / 255;
  const mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn;
  let h = 0;
  if (d > 0) h = mx === r ? ((g - b) / d + 6) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h / 6, mx === 0 ? 0 : d / mx, mx];
}
function fromHsb(h, s, v) {
  const i = Math.floor(h * 6) % 6, f = h * 6 - Math.floor(h * 6);
  const p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s);
  return [[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][i];
}
function vivid(hex, v) {
  const [h, s, b] = hsb(hex);
  const depth = smoothstep(0.02, 0.9, b);
  const rgb = s < 0.12 ? fromHsb(h, s, v * 0.55 * (0.32 + 0.68 * depth))
                       : fromHsb(h, clamp(s * 1.3 + 0.15, 0.62, 1), v * (0.5 + 0.5 * depth));
  return rgb.map((c) => Math.pow(c, 2.2));
}
const backdropOf = (a, b) => [vivid(a, 0.3), vivid(b, 0.36)];
const cssHex = (h) => '#' + h.toString(16).padStart(6, '0');
// Made-up album covers for the lyric scene: the first is this flower's own.
const ALBUMS = [[0xC2185B, 0xF8BBD0], [0x0E7C86, 0x3949AB], [0xE65100, 0x8E0038], [0x6A1B9A, 0x1E88E5]];

// ---------------------------------------------------------------------------------------------
// A made-up song, sung on an 84 bpm beat, drawn the way the app draws its lyrics: a line rises in
// letter by letter, each word fills with light as it's sung, loud words are bigger and held notes
// swell, a second voice sings smaller underneath, and a said line drifts up, flares once in the
// album's colour and melts into light while the next rises in below it. All of it is worked out from
// the time since the lyric began, so every pass looks the same.

const BPM = 84, BEAT = 60 / BPM;
// A line's words, each [text, beat it's sung on, beats it's held, loudness 1…1.32, held 0…1], and
// its second voice's words the same way. null is a quiet part. A line lasts 8 beats, a quiet part 4.
const SONG = [
  { main: [['Light', 0.6, 0.6], ['me', 1.2, 0.4], ['up', 1.6, 0.9, 1.1], ['in', 2.6, 0.4],
           ['evening', 3.0, 1.1], ['colours', 4.1, 1.9, 1.2, 1]],
    second: [['evening', 4.6, 0.6], ['colours', 5.2, 0.8]] },
  { main: [['turn', 0.6, 0.6], ['me', 1.2, 0.4], ['slowly,', 1.6, 1.3], ['call', 3.1, 0.6],
           ['my', 3.7, 0.4], ['name', 4.1, 2.0, 1.2, 1]] },
  null,
  { main: [['I', 0.6, 0.3], ['will', 0.9, 0.5], ['BLOOM', 1.5, 1.4, 1.32, 0.6], ['before', 3.1, 0.8],
           ['the', 3.9, 0.3], ['chorus', 4.2, 1.3]] },
  { main: [['and', 0.6, 0.4], ['fall', 1.0, 1.0, 1.1, 0.4], ['the', 2.1, 0.3], ['moment', 2.4, 0.9],
           ['that', 3.3, 0.4], ['it', 3.7, 0.3], ['ends', 4.0, 1.4]],
    second: [['oh,', 4.7, 0.4], ['it', 5.1, 0.3], ['ends', 5.4, 0.8]] },
  null,
];
const slotBeats = (k) => (SONG[k] ? 8 : 4);
// Where each part starts in one pass of the song, in seconds, and how long a pass is.
const SLOT_AT = SONG.map((_, k) => SONG.slice(0, k).reduce((a, __, j) => a + slotBeats(j), 0) * BEAT);
const PASS = SONG.reduce((a, _, k) => a + slotBeats(k), 0) * BEAT;
const LEAD = 0.42, RISE = 0.45, LEAVE = 0.9;       // as the app's `LyricStage`
const smooth = (x) => { const c = clamp(x, 0, 1); return c * c * (3 - 2 * c); };   // as the app's
// A going letter's glow flaring in the album colour: up quickly as it starts to go, held a moment,
// gone by two thirds of the way (the app's `LyricLook.flare`).
const flareOf = (away) => 0.95 * smooth(away / 0.15) * (1 - smooth((away - 0.3) / (2 / 3 - 0.3)));

// When each line goes, in seconds from the start of its part: a little after it has been said, and in
// time for the next part (the app's `LyricStage.exitAt`); its letters go over `spread`, each in LEAVE.
const TIMES = SONG.map((song, k) => {
  if (!song) return { exitAt: Infinity, spread: 0, gone: slotBeats(k) * BEAT };
  const words = [...song.main, ...(song.second || [])];
  const said = Math.max(...words.map(([, beat, beats]) => (beat + beats) * BEAT));
  const sungAt = song.main[0][1] * BEAT;
  const nextAt = slotBeats(k) * BEAT + (SONG[(k + 1) % SONG.length]?.main[0][1] ?? 0.6) * BEAT;
  const spread = Math.min(0.3, 0.012 * words.reduce((a, w) => a + w[0].length, 0));
  const exitAt = Math.max(Math.min(said + 0.55, nextAt - LEAD - 0.15), sungAt + 0.3);
  return { exitAt, spread, gone: exitAt + spread + LEAVE };
});

const lyricEl = document.querySelector('.lyric');
const coverEl = document.querySelector('.cover');

// The glow of sung words: the album's liveliest colour, made bright; the second voice's, its other
// colour when that's a different hue, otherwise blush. As the app's `LyricLook.colours`.
function glowsOf([a, b]) {
  const lift = (hex) => { const [h, s, v] = hsb(hex); return fromHsb(h, Math.min(s, 0.72), Math.max(v, 0.95)).map((c) => Math.round(c * 255)); };
  const score = (hex) => { const [, s, v] = hsb(hex); return s * 0.7 + v * 0.3; };
  const [m, o] = score(a) >= score(b) ? [a, b] : [b, a];
  const apart = Math.abs(hsb(m)[0] - hsb(o)[0]);
  return { main: lift(m), second: Math.min(apart, 1 - apart) > 0.08 && hsb(o)[1] > 0.18 ? lift(o) : [255, 189, 222] };
}
const rgba = ([r, g, b], a) => `rgba(${r}, ${g}, ${b}, ${clamp(a, 0, 1).toFixed(3)})`;

const lyric = {
  start: null, album: 0, colours: glowsOf(ALBUMS[0]), shown: new Map(), settled: false,

  // Lays out part k (a line, or the quiet part's dots) in a layer of its own, and works out when
  // each letter is sung and when the line goes, in seconds from the start of its part.
  build(k) {
    const song = SONG[k];
    const root = document.createElement('span');
    root.className = 'line';
    const line = { k, root, letters: [], dots: [], ...TIMES[k] };
    if (!song) {
      const row = document.createElement('span');
      row.className = 'voice main';
      for (let d = 0; d < 3; d++) {
        const el = document.createElement('span');
        el.className = 'dot';
        row.append(el);
        line.dots.push(el);
      }
      root.append(row);
      lyricEl.append(root);
      return line;
    }
    const mainCount = song.main.reduce((a, w) => a + w[0].length, 0);
    const total = mainCount + (song.second || []).reduce((a, w) => a + w[0].length, 0);
    const stagger = Math.min(0.012, 0.3 / Math.max(total, 1));
    let order = 0;
    const voice = (words, cls, appearFrom, first) => {
      const row = document.createElement('span');
      row.className = 'voice ' + cls;
      words.forEach(([text, beat, beats, loud = 1, held = 0], wi) => {
        const w = document.createElement('span');
        w.className = 'w';
        if (loud !== 1) w.style.fontSize = loud + 'em';
        const t0 = beat * BEAT, t1 = (beat + beats) * BEAT, d = t1 - t0, n = text.length;
        const slow = d / n >= 0.07 && d >= 0.3;               // filled letter by letter, or all at once
        const fill = slow ? d * 0.85 : Math.min(0.12, d);
        [...text].forEach((ch, c) => {
          const el = document.createElement('span');
          el.className = 'l';
          el.textContent = ch;
          w.append(el);
          line.letters.push({
            el, cls, start: t0 + fill * c / n, span: fill / n, end: t1, wordStart: t0, index: c, count: n,
            held, quick: !slow, order, appear: appearFrom + stagger * (order - first),
          });
          order++;
        });
        row.append(w);
        if (wi < words.length - 1) row.append(' ');
      });
      root.append(row);
    };
    voice(song.main, 'main', song.main[0][1] * BEAT - LEAD, 0);
    const second = song.second || [];
    voice(second, 'second', second.length ? second[0][1] * BEAT - LEAD : 0, mainCount);
    lyricEl.append(root);
    line.total = order;
    return line;
  },

  // The tallest part, so the words below never move when a line has a second voice or wraps.
  reserve() {
    if (!lyricEl) return;
    this.clear();
    lyricEl.style.minHeight = '';
    let most = 0;
    SONG.forEach((_, k) => { const l = this.build(k); most = Math.max(most, l.root.offsetHeight); l.root.remove(); });
    lyricEl.style.minHeight = most + 'px';
  },

  clear() { for (const l of this.shown.values()) l.root.remove(); this.shown.clear(); },

  setAlbum(album) {
    this.album = album;
    this.colours = glowsOf(ALBUMS[album]);
    showCover(album);
  },

  stop() { this.start = null; this.settled = false; this.clear(); },

  update(time) {
    if (!lyricEl || this.pinned) return;
    if (this.settled) { this.settled = false; this.clear(); }
    if (this.start == null) this.start = Math.ceil(time / BEAT) * BEAT;   // begin on the next beat
    const t = Math.max(time - this.start, 0);
    const pass = Math.floor(t / PASS);
    let k = SONG.length - 1;
    while (k > 0 && t - pass * PASS < SLOT_AT[k]) k--;
    const album = Math.floor((pass * SONG.length + k) / 3) % ALBUMS.length;   // a new "album" after each quiet part
    if (album !== this.album) this.setAlbum(album);
    this.show(t, Math.exp(-4 * ((t / BEAT) % 1)));
  },

  // Everything on show t seconds into the song: the part being sung, and the one before it while it
  // is still drifting away.
  show(t, pulse) {
    const pass = Math.floor(t / PASS), inPass = t - pass * PASS;
    let k = SONG.length - 1;
    while (k > 0 && inPass < SLOT_AT[k]) k--;
    const entry = pass * SONG.length + k, into = inPass - SLOT_AT[k];
    const want = [[entry, k, into]];
    const pk = (k + SONG.length - 1) % SONG.length, pt = into + slotBeats(pk) * BEAT;
    if (entry > 0 && pt < TIMES[pk].gone) want.unshift([entry - 1, pk, pt]);
    for (const [e, line] of this.shown) if (!want.some(([w]) => w === e)) { line.root.remove(); this.shown.delete(e); }
    for (const [e, kk, tt] of want) {
      let line = this.shown.get(e);
      if (!line) {
        line = this.build(kk);
        this.shown.set(e, line);
        // The part before stays underneath the one coming in.
        if (e < entry) lyricEl.prepend(line.root);
      }
      this.draw(line, tt, pulse);
    }
  },

  // How every letter of a line looks t seconds into its part, as the app's `LyricLook.state`.
  draw(line, t, pulse, settled = false) {
    const { main, second } = this.colours;
    if (line.dots.length) {
      const beats = t / BEAT;
      const here = settled ? 1 : smooth(beats / 0.5) * (1 - smooth((beats - 3.3) / 0.6));
      line.dots.forEach((el, d) => {
        const lit = settled ? 1 : smooth((beats - 0.6 - d) / 0.6);
        el.style.opacity = here.toFixed(3);
        el.style.background = rgba([255, 236 + 19 * lit | 0, 244 + 11 * lit | 0], 0.2 + 0.8 * lit);
        el.style.boxShadow = `0 0 0.5em ${rgba(main, 0.9 * lit * (0.85 + 0.15 * pulse))}`;
      });
      return;
    }
    for (const L of line.letters) {
      const inA = settled ? 1 : smooth((t - L.appear) / RISE);
      const delay = line.total > 1 ? line.spread * L.order / (line.total - 1) : 0;
      const away = settled ? 0 : smooth((t - line.exitAt - delay) / LEAVE);
      const fill = settled ? 1 : clamp((t - L.start) / L.span, 0, 1);
      const lightUp = settled ? 1 : smooth((t - L.start) / 0.15);
      const sing = settled ? 0.7 : lightUp * (1 - smooth((t - L.end) / 0.9));
      const glow = sing * (0.85 + 0.15 * pulse);
      const hold = settled ? 0 : L.held * smooth((t - L.wordStart) / 0.4) * (1 - smooth((t - L.end) / 0.35));
      let swell = 1 + 0.05 * hold;
      if (L.quick && !settled) {
        const u = (t - L.wordStart) / 0.22;
        if (u > 0 && u < 1) swell = Math.max(swell, 1 + 0.04 * Math.sin(Math.PI * u));
      }
      const half = (L.count - 1) / 2, step = Math.min(0.015, 0.05 / Math.max(half, 1));
      const spread = (L.index - half) * step * hold;
      const opacity = inA * (1 - away);
      // Going, it keeps moving the way it came in: up, a little bigger, softening as it melts into
      // light, its glow flaring in the album colour at its own brightness while the letter fades.
      const lift = 0.6 * away, grow = 1 + 0.08 * away;
      const flare = inA * lightUp * flareOf(away);
      const glowing = fill > 0 ? Math.max(glow * opacity, flare) : 0;
      const s = L.el.style;
      s.transform = `translate(${spread.toFixed(4)}em, ${((1 - inA) * 0.4 - lift).toFixed(4)}em) scale(${(swell * grow).toFixed(4)})`;
      const blur = (1 - inA) * 0.11 + away * 0.2;
      s.filter = blur > 0.004 ? `blur(${blur.toFixed(3)}em)` : '';
      s.color = rgba([255, 236 + 19 * fill | 0, 244 + 11 * fill | 0], (0.22 + 0.78 * fill) * opacity);
      const tint = L.cls === 'second' ? second : main;
      // The flare also gets a wider halo of its own, so it reads as light even as the letter fades.
      s.textShadow = glowing > 0.01
        ? `0 0 0.4em ${rgba(tint, 0.85 * glowing)}, 0 0 0.06em ${rgba([255, 255, 255], 0.5 * glow * opacity)}` +
          (fill > 0 && flare > 0.01 ? `, 0 0 0.9em ${rgba(tint, 0.7 * flare)}` : '')
        : 'none';
    }
  },

  // Reduced motion: the first line, sung and still.
  still() {
    if (!lyricEl || this.settled) return;
    this.clear();
    const line = this.build(0);
    this.shown.set(-2, line);
    this.settled = true;
    this.draw(line, 0, 0, true);
  },
};
if (lyricEl) {
  // Lay out again when the width or the font changes, so the room kept fits the tallest part.
  const relayout = () => { const was = lyric.settled; lyric.reserve(); lyric.settled = false; if (was) lyric.still(); };
  lyric.reserve();
  document.fonts?.ready.then(relayout);
  // Only the room it's given matters, never its own words (a new line must not lay it all out again).
  const row = lyricEl.parentElement;
  let width = row.offsetWidth;
  new ResizeObserver(() => {
    if (row.offsetWidth === width) return;
    width = row.offsetWidth;
    relayout();
  }).observe(row);
}
function showCover(k) {
  if (!coverEl) return;
  const [a, b] = ALBUMS[k];
  coverEl.classList.add('swap');
  setTimeout(() => {
    coverEl.style.setProperty('--cover', `radial-gradient(circle at 30% 28%, ${cssHex(b)}, ${cssHex(a)} 72%)`);
    coverEl.classList.remove('swap');
  }, still ? 0 : 260);
}
showCover(0);

// ---------------------------------------------------------------------------------------------

async function main() {
  if (!supported()) { root.classList.add('still'); return; }
  let v;
  try {
    v = await createVesper(canvas, { mobile });
  } catch (err) {
    console.warn('Vesper: the live scene could not load, so the page shows pictures instead.', err);
    root.classList.add('still');
    return;
  }
  const { camera, S } = v;
  // Phones take the graphics away from a page you've left, and usually give them back when you return
  // (three.js then builds everything again). Until they do, the still of the app stands in; only if
  // they never do does the page turn into its version with pictures.
  let lost = false, waited = 0;
  canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); lost = true; waited = 0; root.classList.remove('live'); });
  canvas.addEventListener('webglcontextrestored', () => {
    if (root.classList.contains('still')) return;
    lost = false; dirty = true; watch.reset();
    requestAnimationFrame(() => root.classList.add('live'));
  });

  // ---- Size: sharp but quick.
  const sharpest = Math.min(devicePixelRatio || 1, mobile && !iOS ? 1.6 : 2);
  let dpr = sharpest;
  let width = 1, height = 1;
  function resize() {
    width = canvas.clientWidth || innerWidth;
    height = canvas.clientHeight || innerHeight;
    v.resize(width, height, dpr);
    dirty = true;
    relayout();
  }
  // Lay out again when anything that matters changes: the window, the words' own size (a font arriving,
  // larger text). Turning a phone keeps you at the same moment of the story.
  let lastWidth = root.clientWidth, here = null;
  function relayout() {
    const turned = root.clientWidth !== lastWidth && here;
    lastWidth = root.clientWidth;
    measure();
    if (turned) {
      const s = layout[here.i], hold = Math.max(s.height - pinH, 1);
      scrollTo({ top: s.start + here.p * hold + here.b * pinH, behavior: 'instant' });
      eased = scrollY;
    }
    slide(scrollY);
    dirty = true;
  }
  let eased = scrollY;
  new ResizeObserver(resize).observe(canvas);
  const words = new ResizeObserver(relayout);
  parts.forEach(({ copy }) => words.observe(copy));
  addEventListener('resize', relayout);
  addEventListener('load', relayout);

  // ---- Shots. Each says where the camera is, what it looks at, its field of view, and where on
  // screen what it looks at sits (ox, oy: -1…1), so the flower stays clear of the words: to their
  // right on a wide screen, above them on a tall one, where scene j's bloom is sized to fill the room
  // its words leave (`size`: how much of the world, from `y` up and down, has to fit there).
  const flowerAt = new V3(1.2, 0.1, 0);
  function roomFor(j, extra = 0) {
    const s = layout[j], top = s.top + extra;
    const h = Math.max(s.bottom - top, 130);
    return { h, oy: 1 - (2 * top + h) / height };
  }
  function orbit(j, target, dist, yaw, pitch, fov, o = {}) {
    let d = dist, oy = 0, ox = tall ? 0 : (o.ox ?? 0.3);
    if (tall) {
      const R = roomFor(j);
      fov += 4; oy = R.oy;
      target = new V3(1.2, o.y ?? 0.66, 0);
      d = (o.size ?? 2.7) * height / (2 * Math.tan(fov * Math.PI / 360) * Math.min(R.h, width * (o.wide ?? 0.8)));
    } else if (height < 520) {                       // a phone on its side: closer, and higher up the stem
      target = target.clone().add(new V3(0, 0.42, 0));
      d *= 0.78;
      ox = 0.45;
    }
    const pos = new V3(Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), Math.cos(yaw) * Math.cos(pitch)).multiplyScalar(d).add(target);
    if (!still) pos.add(new V3(0.2 * Math.sin(S.time * 0.11), 0.08 * Math.sin(S.time * 0.15), 0).multiplyScalar(d / 7.4));
    return {
      pos, look: target.clone(), fov, ox, oy,
      near: o.near ?? 0.1, scrim: o.scrim ?? 0.55,
    };
  }
  // The close-up: a point on the bloom's near side, so its rows of words fill the view.
  // From just above the near rim, looking down into the cup, its walls are rows of the title, big
  // enough to read. So many rows overlap there that the glow is turned down by half.
  function diveShot() {
    const bc = v.bloomWorld;
    const pos = new V3(-0.2, 0.57, 1.7).add(bc), look = new V3(-0.15, 0.27, 0.3).add(bc);
    if (tall) pos.add(new V3(0, 0.15, 0.45));
    if (!still) pos.add(new V3(0.05 * Math.sin(S.time * 0.21), 0.03 * Math.sin(S.time * 0.17), 0));
    return { pos, look, fov: tall ? 38 : 30, ox: tall ? 0 : height < 520 ? 0.5 : width < 1240 ? 0.42 : 0.3, oy: tall ? roomFor(1).oy * 0.8 : 0, near: 0.03, scrim: 0.86, exposure: 0.5 };
  }
  // The ride (BloomScene's ride camera): beside the dragon's head, level with it, always facing the
  // bloom, zoomed so the bloom keeps one size, and springing after the dragon so it never jerks.
  const RIDER = 0;
  const ride = { pos: new V3(), vel: new V3(), fov: 50, seeded: false };
  const head = new V3();
  function rideShot(dt) {
    const d = v.dragons[RIDER];
    const bc = v.bloomWorld, br = v.bloomRadius;
    d.head.updateWorldMatrix(true, false);
    head.setFromMatrixPosition(d.head.matrixWorld);
    const out = new V3(head.x - bc.x, 0, head.z - bc.z);
    const reach = out.length();
    if (reach > 1e-3) out.divideScalar(reach); else out.set(0, 0, 1);
    const R = tall ? roomFor(SCENE.ride, 44) : null;   // below the title
    const size = tall ? clamp(Math.min(R.h * 1.08, width * 0.9) / height, 0.2, 0.7) : 0.66;   // the bloom's share of the view's height
    const rise = clamp((head.y - bc.y) * 0.5, -0.9, 0.7) + 0.08;
    const need = br / (size * Math.tan(66 * Math.PI / 360));
    const across = Math.max(reach, Math.sqrt(Math.max(need * need - rise * rise, 0)));
    const seat = new V3(bc.x, bc.y + rise, bc.z).addScaledVector(out, across);
    if (!ride.seeded) { ride.pos.copy(seat); ride.vel.set(0, 0, 0); ride.seeded = true; }
    const w = 6;
    const pull = new V3().subVectors(seat, ride.pos).multiplyScalar(w * w).addScaledVector(ride.vel, -2 * w);
    ride.vel.addScaledVector(pull, dt);
    ride.pos.addScaledVector(ride.vel, dt);
    const dist = Math.max(ride.pos.distanceTo(bc), 0.3);
    const want = 2 * Math.atan((br / dist) / size) * 180 / Math.PI;
    ride.fov += (clamp(want, tall ? 30 : 40, 66) - ride.fov) * (still ? 1 : Math.min(dt * 3, 1));
    return { pos: ride.pos.clone(), look: bc.clone(), fov: ride.fov, ox: tall ? 0 : height < 520 ? 0.45 : 0.3, oy: tall ? R.oy : 0, near: 0.03, scrim: 0.62, exposure: tall ? 0.8 : 1 };
  }
  const SHOTS = [
    () => orbit(0, flowerAt, 7.6, 0, 0.06, 36, { scrim: 0.55, size: 2.25, y: 0.62 }),                                 // grow
    () => diveShot(),                                                                             // words
    () => orbit(2, new V3(1.2, 0.25, 0), 6.4, -0.55, -0.16, 44, { scrim: 0.6, size: 3.3, wide: 0.92 }),   // dragons
    () => orbit(3, new V3(1.2, 0.15, 0), 7.6, 0.14, 0.05, 36, { ox: 0.33, scrim: 0.68 }),        // lyrics
    (dt) => rideShot(dt),                                                                         // ride
    () => orbit(5, new V3(1.2, -0.45, 0), 7.9, 0.42, 0.13, 40, { scrim: 0.6, y: 0, size: 4, wide: 0.95 }), // ending
    () => orbit(6, new V3(1.2, 0.05, 0), 8.2, -0.25, 0.06, 36, { ox: 0.34, scrim: 0.78 }),       // next
  ];
  function blend(a, b, w) {
    if (w <= 0) return a;
    if (w >= 1) return b;
    return {
      pos: a.pos.clone().lerp(b.pos, w), look: a.look.clone().lerp(b.look, w), fov: mix(a.fov, b.fov, w),
      ox: mix(a.ox, b.ox, w), oy: mix(a.oy, b.oy, w), near: Math.min(a.near, b.near), scrim: mix(a.scrim, b.scrim, w),
      exposure: mix(a.exposure ?? 1, b.exposure ?? 1, w),
    };
  }
  function place(sh) {
    camera.position.copy(sh.pos);
    camera.up.set(0, 1, 0);
    camera.lookAt(sh.look);
    camera.fov = sh.fov;
    camera.near = sh.near;
    camera.setViewOffset(width, height, -sh.ox * width / 2, sh.oy * height / 2, width, height);
    v.setExposure(sh.exposure ?? 1);
  }

  // ---- Turning the flower by dragging it (sideways; vertical swipes still scroll). With a finger,
  // from anywhere but a link or a question: on a phone the words take up half the screen.
  let drag = null, spinVel = 0;
  addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || !e.isPrimary) return;
    const finger = e.pointerType === 'touch';
    if (finger ? e.target.closest?.('a, button, summary') : e.target !== canvas) return;
    drag = { id: e.pointerId, x: e.clientX, t: e.timeStamp };
    spinVel = 0;
    if (!finger) canvas.setPointerCapture(e.pointerId);
    canvas.classList.add('dragging');
  });
  addEventListener('pointermove', (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    const turn = (e.clientX - drag.x) * (5.5 / Math.max(width, 400));
    const dts = Math.max((e.timeStamp - drag.t) / 1000, 1 / 240);
    S.yawExtra += turn;
    spinVel = mix(spinVel, turn / dts, 0.4);
    drag.x = e.clientX; drag.t = e.timeStamp;
    dirty = true;
  });
  const release = (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    if (e.timeStamp - drag.t > 90) spinVel = 0;          // held still before letting go
    drag = null;
    canvas.classList.remove('dragging');
  };
  addEventListener('pointerup', release);
  addEventListener('pointercancel', release);

  // ---- What happens, scene by scene.
  const BEAT_STRENGTH = [0.25, 0.25, 0.45, 1, 0.55, 0.6, 0.35];
  let lastBeat = Math.floor(S.time / BEAT);
  let dragons = 'gone', dragonFade = 0;
  // Each breath of fire waits at its own point in the ending, so none can go off after you've left it.
  const FIRE = [[0.62, [0]], [0.7, [1]], [0.78, [2]], [0.86, [0, 1, 2]]];
  const fireArmed = FIRE.map(() => true);
  let burstArmed = true;
  const albumNow = v.backdropColours.map((c) => c.slice());
  const albumGoal = albumNow.map((c) => c.slice());
  const N = v.petalCount;
  const shedAt = Array.from({ length: N }, (_, k) => 0.04 + 0.78 * k / Math.max(N - 1, 1));
  const clockFill = document.querySelector('.clock');
  const clockTime = document.querySelector('.clock-time');
  let shownKey = '';

  function weightOf(at, j) {
    const w = ease(at.b);
    return (at.i === j ? 1 - w : 0) + (at.i + 1 === j ? w : 0);
  }

  function happen(at, dt, rushing = false) {
    const s = at.i + at.b;

    // The beat: steady, strongest where the lyric is sung, and never during the flower's growth.
    const n = Math.floor(S.time / BEAT);
    if (n !== lastBeat) {
      lastBeat = n;
      if (!still && !v.introRunning) {
        let st = 0;
        for (let j = 0; j < BEAT_STRENGTH.length; j++) st += weightOf(at, j) * BEAT_STRENGTH[j];
        v.beat(st, n % 4 === 0);
      }
    }

    // The dragons sweep in halfway to their scene, and fade away if you scroll back above it.
    const want = s >= SCENE.words + 0.45;
    if (want) {
      if (dragons === 'gone') {
        if (still) v.settleDragons(); else v.flyIn([0, 0.5, 1.0], 3.0);
        dragonFade = 1;
      }
      dragons = 'in';
      dragonFade = Math.min(1, dragonFade + dt / 0.5);
    } else if (dragons !== 'gone') {
      dragons = 'leaving';
      dragonFade -= still ? 1 : dt / 0.6;
      if (dragonFade <= 0) { v.hideDragons(); dragons = 'gone'; dragonFade = 0; }
    }
    const rideE = weightOf(at, SCENE.ride);
    v.dragons.forEach((d, k) => {
      d.fade.value = dragonFade * (k === RIDER ? 1 - smoothstep(0.25, 0.85, rideE) : 1);
    });
    if (rideE <= 0) ride.seeded = false;
    root.style.setProperty('--ride', rideE.toFixed(3));

    // Close up, the flower turns slower, so its words can be read.
    S.turn = 1 - 0.85 * weightOf(at, SCENE.words);

    // The lyric, and the album colours behind it.
    const lyricW = weightOf(at, SCENE.lyrics);
    if (lyricW > 0) { if (still) lyric.still(); else lyric.update(S.time); } else lyric.stop();
    const pair = lyricW > 0.5 ? ALBUMS[lyric.album] : ALBUMS[0];
    const goal = backdropOf(pair[0], pair[1]);
    for (let c = 0; c < 2; c++) for (let x = 0; x < 3; x++) {
      albumGoal[c][x] = goal[c][x];
      albumNow[c][x] += (albumGoal[c][x] - albumNow[c][x]) * (still ? 1 : Math.min(dt * 1.4, 1));
    }
    v.setBackdrop(albumNow[0], albumNow[1]);

    // The ending: the song's clock runs out as you scroll, the petals fall one by one, then fire,
    // then the flare on the last second. Past it the flower grows back all at once.
    const ending = at.i === SCENE.ending && at.b < 0.45;
    const song = at.i < SCENE.ending ? 0 : at.i > SCENE.ending ? 1 : at.p;
    if (clockFill) clockFill.style.setProperty('--song', song.toFixed(4));
    if (clockTime) {
      const secs = Math.round(160 + song * 62);
      clockTime.textContent = `${Math.floor(secs / 60)}:${String(secs % 60).padStart(2, '0')}`;
    }
    const regrowing = s >= SCENE.ending + 0.45;
    for (let k = 0; k < N; k++) {
      const fall = ending && at.p > shedAt[k];
      if (fall && !v.isReleased(k)) v.releasePetal(k);
      else if (!fall && v.isReleased(k)) v.restorePetal(k, regrowing ? 1.6 : 0.7, regrowing ? 0.45 * k / N : 0);
    }
    // As they fall, the bud beside them opens (BloomScene.budOpening); it shuts again as the flower grows back.
    v.setBud(ending ? clamp((at.p - shedAt[0]) / (shedAt[N - 1] - shedAt[0]), 0, 1) : 0);
    FIRE.forEach(([from, who], j) => {
      if (!ending || at.p < from - 0.05) fireArmed[j] = true;
      else if (fireArmed[j] && at.p >= from) {
        fireArmed[j] = false;
        if (!still && !rushing) who.forEach((k) => v.breathe(k));
      }
    });
    if (!ending || at.p < 0.88) burstArmed = true;
    else if (burstArmed && at.p >= 0.93) { burstArmed = false; if (!still && !rushing) v.burst(); }
  }

  // ---- Each frame.
  let lastT = performance.now();
  let dirty = true;
  // Too slow for this many pixels? Draw fewer, until it's smooth. If fewer pixels don't make it faster,
  // something else is holding it back (an iPhone saving power draws 30 a second): go back to sharp.
  const watch = {
    since: 0, frames: 0, before: 0, from: sharpest, slow: 0, done: false,
    reset() { this.since = performance.now() + 700; this.frames = 0; },
    frame(now) {
      if (this.done || still || document.hidden) return this.reset();
      if (now < this.since) return;
      if (++this.frames < 20 && now - this.since < 1500) return;
      if (now - this.since < 900) return;
      const each = (now - this.since) / this.frames;
      if (this.before && each > this.before * 0.92) { dpr = this.from; this.done = true; resize(); return; }
      if (each < 1000 / 48) { this.before = 0; this.slow = 0; return this.reset(); }
      if (!this.before && ++this.slow < 2) return this.reset();        // one stutter isn't a slow phone
      if (dpr <= 0.76) { this.done = true; return; }
      this.before = each; this.from = dpr;
      dpr = Math.max(0.75, dpr * (each > 45 ? 0.6 : 0.78));
      resize();
      this.reset();
    },
  };
  watch.reset();
  document.addEventListener('visibilitychange', () => watch.reset());
  function frame(now) {
    if (root.classList.contains('still')) return;
    requestAnimationFrame(frame);
    if (lost) {
      waited += clamp((now - lastT) / 1000, 0, 0.1);
      lastT = now;
      if (waited > 6) {
        root.classList.add('still');                    // shorter scenes: stay at the same one
        if (here && here.i + here.b > 0.5) sections[Math.round(here.i + here.b)].scrollIntoView();
      }
      return;
    }
    watch.frame(now);
    tick(now);
  }
  function tick(now, forced) {
    const dt = forced ?? clamp((now - lastT) / 1000, 0, 0.1);
    lastT = now;
    // The camera follows the scroll a touch behind it, so a notched wheel still glides.
    eased = still || Math.abs(scrollY - eased) < 0.5 ? scrollY : eased + (scrollY - eased) * Math.min(dt * 9, 1);
    slide(scrollY);
    here = where(scrollY);
    let at = where(eased);
    if (still) at = at.b > 0.5 ? { i: at.i + 1, p: 0, b: 0 } : { i: at.i, p: at.p, b: 0 };
    // A jump (the End key, a scrollbar drag) sweeps the camera through the scenes in between: it
    // shows them passing, but sets off no fire or flare on the way. Ordinary scrolling, even a fast
    // flick, keeps the camera well within half a screen of the page.
    happen(at, dt, Math.abs(scrollY - eased) > 0.4 * pinH);
    if (!drag && !still) {
      S.yawExtra += spinVel * dt;
      spinVel *= Math.exp(-dt * 2.2);
    }
    if (still) {
      // Nothing moves, so draw only when something changed.
      const key = `${at.i}:${Math.round(at.p * 24)}:${width}x${height}:${laidOut}:${S.yawExtra.toFixed(3)}`;
      shade(at, 0.7);
      if (!dirty && key === shownKey) return;
      shownKey = key;
    }
    dirty = false;
    v.step(dt, still);
    const a = SHOTS[at.i](dt);
    const b = at.b > 0 && at.i + 1 < SHOTS.length ? SHOTS[at.i + 1](dt) : null;
    const sh = b ? blend(a, b, ease(at.b)) : a;
    place(sh);
    shade(at, sh.scrim);
    v.render();
  }
  // The dark behind the words: at their side, or on a tall screen from just above them down, following
  // the last scene's words up over the flower as they scroll.
  let shaded = '';
  function shade(at, dark) {
    const topOf = (j) => (j === layout.length - 1 ? Math.max(layout[j].bottom - Math.max(eased - layout[j].start, 0), 0) : layout[j].bottom);
    const top = !tall ? 0 : at.b > 0 && at.i + 1 < layout.length ? mix(topOf(at.i), topOf(at.i + 1), ease(at.b)) : topOf(at.i);
    const look = `${top.toFixed(0)}|${(tall ? 0.72 + 0.28 * dark : dark).toFixed(3)}`;
    if (look === shaded) return;
    shaded = look;
    const [y, o] = look.split('|');
    scrimEl.style.transform = tall ? `translateY(${y}px)` : '';
    root.style.setProperty('--scrim', o);
  }

  motionQuery.addEventListener?.('change', (e) => {
    still = e.matches;
    dirty = true;
    if (still) v.finishIntro();
  });

  resize();
  const start = where(scrollY);
  if (still || start.i + start.b > 0.6) v.finishIntro(); else v.startIntro();
  // Draw once before showing it, so a shader that won't build falls back to the pictures.
  try {
    happen(start, 0);
    v.step(0, still);
    place(SHOTS[start.i](0));
    v.render();
  } catch (err) {
    console.warn('Vesper: the live scene could not be drawn, so the page shows pictures instead.', err);
    root.classList.add('still');
    return;
  }
  root.classList.add('live');
  requestAnimationFrame(frame);

  // For checking the page by hand: ?debug exposes the scene and a way to advance it frame by frame.
  if (new URLSearchParams(location.search).has('debug')) {
    window.vesper = {
      v, where, SHOTS, SCENE, lyric, watch,
      get layout() { return { tall, pinH, dpr, width, height, parts: layout }; },
      // The lyric t seconds into the made-up song (album a), as it would be drawn then.
      sing(t, a = 0) { lyric.pinned = true; if (lyric.album !== a) lyric.setAlbum(a); lyric.show(t, 0.5); },
      unpin() { lyric.pinned = false; lyric.stop(); },
      run(seconds, fps = 60) { for (let k = 0; k < seconds * fps; k++) tick(performance.now(), 1 / fps); },
    };
  }
}

main();
